//go:build !distro_binary

package main

import (
	"bufio"
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/distros"
	"github.com/duxlabs-dev/dux-shell/core/internal/errdefs"
	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/duxlabs-dev/dux-shell/core/internal/netfetch"
	"github.com/duxlabs-dev/dux-shell/core/internal/privesc"
	"github.com/duxlabs-dev/dux-shell/core/internal/server/sysupdate"
	"github.com/duxlabs-dev/dux-shell/core/internal/utils"
	"github.com/duxlabs-dev/dux-shell/core/internal/version"
	"github.com/spf13/cobra"
)

var (
	updateYes          bool
	updateSyncUpstream bool
	updatePushOrigin   bool
)

const (
	dumbShellOriginURL   = "https://github.com/thatmechguy/dumbshell.git"
	dumbShellUpstreamURL = "https://github.com/duxlabs-dev/dux-shell.git"
)

var updateCmd = &cobra.Command{
	Use:     "update",
	Short:   "Update DumbShell to the latest version",
	Long:    "Update DumbShell from https://github.com/thatmechguy/dumbshell, optionally merging upstream DMS (duxlabs-dev/dux-shell) updates automatically",
	PreRunE: shellApp.ResolveConfig,
	Run: func(cmd *cobra.Command, args []string) {
		runUpdate()
	},
}

var updateCheckCmd = &cobra.Command{
	Use:   "check",
	Short: "Check if updates are available for DumbShell",
	Long:  "Check for available updates from DumbShell origin and upstream DMS without applying them",
	Run: func(cmd *cobra.Command, args []string) {
		runUpdateCheck()
	},
}

func init() {
	updateCmd.Flags().BoolVarP(&updateYes, "yes", "y", false, "Apply update without interactive confirmation")
	updateCmd.Flags().BoolVarP(&updateSyncUpstream, "upstream", "u", false, "Also fetch and merge upstream DMS (duxlabs-dev/dux-shell) changes before rebuilding")
	updateCmd.Flags().BoolVar(&updatePushOrigin, "push", false, "Push merged upstream changes to origin after a successful --upstream sync")
}

func findDumbShellSourceDir() string {
	candidates := []string{}
	if envDir := strings.TrimSpace(os.Getenv("DUMBSHELL_SRC_DIR")); envDir != "" {
		candidates = append(candidates, envDir)
	}
	if homeDir, err := os.UserHomeDir(); err == nil {
		candidates = append(candidates,
			filepath.Join(homeDir, ".local", "share", "dumbshell", "src"),
			filepath.Join(homeDir, ".config", "quickshell", "dumbshell"),
		)
	}
	for _, dir := range candidates {
		if info, err := os.Stat(filepath.Join(dir, ".git")); err == nil && info != nil {
			if _, err := os.Stat(filepath.Join(dir, "Makefile")); err == nil {
				return dir
			}
		}
	}
	return ""
}

func gitTrimmedOutput(dir string, args ...string) (string, error) {
	cmd := exec.Command("git", append([]string{"-C", dir}, args...)...)
	out, err := cmd.Output()
	return strings.TrimSpace(string(out)), err
}

func checkDumbShellSourceUpdate(srcDir string) (localRev, remoteRev, branch string, behind int, err error) {
	branch, err = gitTrimmedOutput(srcDir, "rev-parse", "--abbrev-ref", "HEAD")
	if err != nil || branch == "" || branch == "HEAD" {
		branch = "main"
	}
	fetchCmd := exec.Command("git", "-C", srcDir, "fetch", "--quiet", "origin", branch)
	if fetchErr := fetchCmd.Run(); fetchErr != nil {
		return "", "", branch, 0, fmt.Errorf("git fetch origin %s failed: %w", branch, fetchErr)
	}
	localRev, err = gitTrimmedOutput(srcDir, "rev-parse", "--short=8", "HEAD")
	if err != nil {
		return "", "", branch, 0, err
	}
	remoteRef := "origin/" + branch
	remoteRev, err = gitTrimmedOutput(srcDir, "rev-parse", "--short=8", remoteRef)
	if err != nil {
		return localRev, "", branch, 0, err
	}
	countStr, err := gitTrimmedOutput(srcDir, "rev-list", "--count", "HEAD.."+remoteRef)
	if err != nil {
		return localRev, remoteRev, branch, 0, err
	}
	fmt.Sscanf(countStr, "%d", &behind)
	return localRev, remoteRev, branch, behind, nil
}

func ensureUpstreamRemote(srcDir string) {
	if _, err := gitTrimmedOutput(srcDir, "remote", "get-url", "upstream"); err != nil {
		_ = exec.Command("git", "-C", srcDir, "remote", "add", "upstream", dumbShellUpstreamURL).Run()
	}
}

func checkUpstreamBehind(srcDir string) (upstreamRev string, behind int, err error) {
	ensureUpstreamRemote(srcDir)
	fetchCmd := exec.Command("git", "-C", srcDir, "fetch", "--quiet", "upstream", "master")
	if fetchErr := fetchCmd.Run(); fetchErr != nil {
		return "", 0, fmt.Errorf("git fetch upstream master failed: %w", fetchErr)
	}
	upstreamRev, err = gitTrimmedOutput(srcDir, "rev-parse", "--short=8", "upstream/master")
	if err != nil {
		return "", 0, err
	}
	countStr, err := gitTrimmedOutput(srcDir, "rev-list", "--count", "HEAD..upstream/master")
	if err != nil {
		return upstreamRev, 0, err
	}
	fmt.Sscanf(countStr, "%d", &behind)
	return upstreamRev, behind, nil
}

func updateDumbShellFromSource(srcDir string) error {
	fmt.Printf("Checking DumbShell updates in %s...\n", srcDir)
	localRev, remoteRev, branch, behindOrigin, err := checkDumbShellSourceUpdate(srcDir)
	if err != nil {
		return err
	}
	fmt.Printf("Current commit:  %s (%s)\n", localRev, branch)
	fmt.Printf("Origin commit:   %s (origin/%s, %d behind)\n", remoteRev, branch, behindOrigin)

	behindUpstream := 0
	upstreamRev := ""
	if updateSyncUpstream {
		uRev, uBehind, uErr := checkUpstreamBehind(srcDir)
		if uErr != nil {
			return uErr
		}
		upstreamRev = uRev
		behindUpstream = uBehind
		fmt.Printf("Upstream DMS:    %s (upstream/master, %d behind)\n", upstreamRev, behindUpstream)
	}

	if behindOrigin == 0 && behindUpstream == 0 {
		fmt.Println("\n✓ DumbShell is already up to date.")
		return errdefs.ErrNoUpdateNeeded
	}

	if behindOrigin > 0 {
		fmt.Printf("\n%d new commit(s) available from origin/%s.\n", behindOrigin, branch)
	}
	if behindUpstream > 0 {
		fmt.Printf("%d new commit(s) available from upstream DMS (upstream/master).\n", behindUpstream)
	}
	if !updateYes && !confirmUpdate() {
		return errdefs.ErrUpdateCancelled
	}

	if behindOrigin > 0 {
		fmt.Printf("\n==> git -C %s pull --ff-only origin %s\n", srcDir, branch)
		c := exec.Command("git", "-C", srcDir, "pull", "--ff-only", "origin", branch)
		c.Stdout = os.Stdout
		c.Stderr = os.Stderr
		if err := c.Run(); err != nil {
			return fmt.Errorf("git pull --ff-only origin %s failed: %w", branch, err)
		}
	}

	if updateSyncUpstream && behindUpstream > 0 {
		fmt.Printf("\n==> git -C %s merge --no-edit upstream/master\n", srcDir)
		c := exec.Command("git", "-C", srcDir, "merge", "--no-edit", "upstream/master")
		c.Stdout = os.Stdout
		c.Stderr = os.Stderr
		if err := c.Run(); err != nil {
			_ = exec.Command("git", "-C", srcDir, "merge", "--abort").Run()
			return fmt.Errorf("upstream merge had conflicts and was cleanly aborted; resolve manually in %s: %w", srcDir, err)
		}
	}

	steps := [][]string{
		{"git", "-C", srcDir, "submodule", "update", "--init", "--recursive", "--depth", "1"},
		{"make", "-C", srcDir, "build"},
	}
	for _, step := range steps {
		fmt.Printf("\n==> %s\n", strings.Join(step, " "))
		c := exec.Command(step[0], step[1:]...)
		c.Stdout = os.Stdout
		c.Stderr = os.Stderr
		if err := c.Run(); err != nil {
			return fmt.Errorf("%s failed: %w", strings.Join(step, " "), err)
		}
	}

	if updateSyncUpstream && updatePushOrigin && behindUpstream > 0 {
		fmt.Printf("\n==> git -C %s push origin %s\n", srcDir, branch)
		c := exec.Command("git", "-C", srcDir, "push", "origin", branch)
		c.Stdout = os.Stdout
		c.Stderr = os.Stderr
		if err := c.Run(); err != nil {
			fmt.Printf("Warning: failed to push merged commit to origin: %v\n", err)
		}
	}

	builtBin := filepath.Join(srcDir, "core", "bin", "dms")
	homeDir, err := os.UserHomeDir()
	if err != nil {
		return err
	}
	binDir := filepath.Join(homeDir, ".local", "bin")
	if err := os.MkdirAll(binDir, 0o755); err != nil {
		return err
	}
	targetBin := filepath.Join(binDir, "dumbshell")
	tmpBin := targetBin + ".new"
	srcFile, err := os.Open(builtBin)
	if err != nil {
		return fmt.Errorf("open built binary: %w", err)
	}
	dstFile, err := os.OpenFile(tmpBin, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, 0o755)
	if err != nil {
		srcFile.Close()
		return fmt.Errorf("create temp binary: %w", err)
	}
	_, copyErr := io.Copy(dstFile, srcFile)
	srcFile.Close()
	closeErr := dstFile.Close()
	if copyErr != nil {
		os.Remove(tmpBin)
		return copyErr
	}
	if closeErr != nil {
		os.Remove(tmpBin)
		return closeErr
	}
	if err := os.Rename(tmpBin, targetBin); err != nil {
		os.Remove(tmpBin)
		return err
	}

	dmsLink := filepath.Join(binDir, "dms")
	_ = os.Remove(dmsLink)
	_ = os.Symlink(targetBin, dmsLink)

	newRev, _ := gitTrimmedOutput(srcDir, "rev-parse", "--short=8", "HEAD")
	if newRev == "" {
		newRev = remoteRev
	}
	fmt.Printf("\n✓ DumbShell updated to %s (%s)\n", newRev, targetBin)
	return nil
}

func runUpdateCheck() {
	fmt.Println("Checking for DumbShell updates...")
	fmt.Println()

	if srcDir := findDumbShellSourceDir(); srcDir != "" {
		localRev, remoteRev, branch, behindOrigin, err := checkDumbShellSourceUpdate(srcDir)
		if err != nil {
			log.Fatalf("Error checking for DumbShell updates: %v", err)
		}
		fmt.Printf("Source:          %s\n", srcDir)
		fmt.Printf("Current commit:  %s (%s)\n", localRev, branch)
		fmt.Printf("Origin commit:   %s (origin/%s, %d behind)\n", remoteRev, branch, behindOrigin)

		upstreamRev, behindUpstream, uErr := checkUpstreamBehind(srcDir)
		if uErr == nil {
			fmt.Printf("Upstream DMS:    %s (upstream/master, %d behind)\n", upstreamRev, behindUpstream)
		}
		fmt.Println()

		if behindOrigin > 0 {
			fmt.Printf("✓ %d DumbShell update(s) available! Run 'dms update' or 'dumbshell update'.\n", behindOrigin)
		} else {
			fmt.Println("✓ DumbShell origin is up to date.")
		}
		if uErr == nil && behindUpstream > 0 {
			fmt.Printf("✓ %d upstream DMS commit(s) available! Run 'dms update --upstream' to merge & rebuild.\n", behindUpstream)
		}
		os.Exit(0)
	}

	shell := sysupdate.ProbeShell(context.Background(), Version)
	switch shell.InstallMethod {
	case sysupdate.InstallPacman, sysupdate.InstallRPM, sysupdate.InstallDpkg, sysupdate.InstallXbps:
		fmt.Printf("Installed as package %s (%s); update it with your package manager.\n", shell.PackageName, shell.InstallMethod)
		os.Exit(0)
	case sysupdate.InstallNix:
		fmt.Println("Managed by Nix; update through your flake or channel.")
		os.Exit(0)
	}

	versionInfo, err := version.GetDMSVersionInfo()
	if err != nil {
		log.Fatalf("Error checking for updates: %v", err)
	}

	fmt.Printf("Current version: %s\n", versionInfo.Current)
	fmt.Printf("Latest version:  %s\n", versionInfo.Latest)
	fmt.Println()

	if versionInfo.HasUpdate {
		fmt.Println("✓ Update available!")
		fmt.Println()
		fmt.Println("Run 'dms update' to install the latest version.")
		os.Exit(0)
	} else {
		fmt.Println("✓ You are running the latest version.")
		os.Exit(0)
	}
}

func runUpdate() {
	if srcDir := findDumbShellSourceDir(); srcDir != "" {
		if err := updateDumbShellFromSource(srcDir); err != nil {
			if errors.Is(err, errdefs.ErrUpdateCancelled) {
				log.Info("Update cancelled.")
				return
			}
			if errors.Is(err, errdefs.ErrNoUpdateNeeded) {
				return
			}
			log.Fatalf("Error updating DumbShell: %v", err)
		}
		log.Info("Update complete! Restarting DumbShell...")
		shellApp.Restart()
		return
	}

	osInfo, err := distros.GetOSInfo()
	if err != nil {
		log.Fatalf("Error detecting OS: %v", err)
	}

	if osInfo.Immutable {
		log.Fatalf("%s is an image-based system (%s). dms lives in the read-only image; update it with 'dms system update' or your image tooling (rpm-ostree, bootc, transactional-update).", osInfo.PrettyName, osInfo.ImmutableReason)
	}

	config, exists := distros.Registry[osInfo.Distribution.ID]
	if !exists {
		log.Fatalf("Unsupported distribution: %s", osInfo.Distribution.ID)
	}

	var updateErr error
	switch config.Family {
	case distros.FamilyArch:
		updateErr = updateArchLinux()
	case distros.FamilySUSE:
		updateErr = updateOtherDistros()
	default:
		updateErr = updateOtherDistros()
	}

	if updateErr != nil {
		if errors.Is(updateErr, errdefs.ErrUpdateCancelled) {
			log.Info("Update cancelled.")
			return
		}
		if errors.Is(updateErr, errdefs.ErrNoUpdateNeeded) {
			return
		}
		log.Fatalf("Error updating DMS: %v", updateErr)
	}

	log.Info("Update complete! Restarting DMS...")
	shellApp.Restart()
}

func updateArchLinux() error {
	homeDir, err := os.UserHomeDir()
	if err == nil {
		dmsPath := filepath.Join(homeDir, ".config", "quickshell", "dms")
		if _, err := os.Stat(dmsPath); err == nil {
			return updateOtherDistros()
		}
	}

	var packageName string
	var isAUR bool
	// AUR name first: pacman -Q matches provides, and dux-shell-git provides dux-shell.
	if isArchPackageInstalled("dux-shell-git") {
		packageName = "dux-shell-git"
		isAUR = true
	} else if isArchPackageInstalled("dux-shell") {
		packageName = "dux-shell"
	} else {
		fmt.Println("Info: No dux-shell package found.")
		fmt.Println("Info: Falling back to git-based update method...")
		return updateOtherDistros()
	}

	if !isAUR {
		fmt.Printf("This will update %s using pacman.\n", packageName)
		if !confirmUpdate() {
			return errdefs.ErrUpdateCancelled
		}

		fmt.Printf("\nRunning: pacman -S %s\n", packageName)
		if err := privesc.Run(context.Background(), "", "pacman", "-S", "--noconfirm", packageName); err != nil {
			fmt.Printf("Error: Failed to update using pacman: %v\n", err)
			return err
		}

		fmt.Println("dms successfully updated")
		return nil
	}

	var helper string
	var updateCmd *exec.Cmd

	if utils.CommandExists("yay") {
		helper = "yay"
		updateCmd = exec.Command("yay", "-S", packageName)
	} else if utils.CommandExists("paru") {
		helper = "paru"
		updateCmd = exec.Command("paru", "-S", packageName)
	} else {
		fmt.Println("Error: Neither yay nor paru found - please install an AUR helper")
		fmt.Println("Info: Falling back to git-based update method...")
		return updateOtherDistros()
	}

	fmt.Printf("This will update Dux Modular Shell using %s.\n", helper)
	if !confirmUpdate() {
		return errdefs.ErrUpdateCancelled
	}

	fmt.Printf("\nRunning: %s -S %s\n", helper, packageName)
	updateCmd.Stdout = os.Stdout
	updateCmd.Stderr = os.Stderr
	err = updateCmd.Run()
	if err != nil {
		fmt.Printf("Error: Failed to update using %s: %v\n", helper, err)
	}

	fmt.Println("dms successfully updated")
	return nil
}

func updateOtherDistros() error {
	homeDir, err := os.UserHomeDir()
	if err != nil {
		return fmt.Errorf("failed to get user home directory: %w", err)
	}

	dmsPath := filepath.Join(homeDir, ".config", "quickshell", "dms")
	_, statErr := os.Stat(dmsPath)
	hasClone := statErr == nil

	versionInfo, err := version.GetDMSVersionInfo()
	if err == nil && !versionInfo.HasUpdate {
		fmt.Println()
		fmt.Printf("Current version: %s\n", versionInfo.Current)
		fmt.Printf("Latest version:  %s\n", versionInfo.Latest)
		fmt.Println()
		fmt.Println("✓ You are already running the latest version.")
		return errdefs.ErrNoUpdateNeeded
	}

	// Release binaries embed the shell; without a clone the binary is the whole install.
	if !hasClone {
		fmt.Println("\nThis will update the dms binary from GitHub releases.")
		if !confirmUpdate() {
			return errdefs.ErrUpdateCancelled
		}
		fmt.Println("\n=== Updating dms binary ===")
		if err := updateDMSBinary(); err != nil {
			return fmt.Errorf("failed to update dms binary: %w", err)
		}
		fmt.Println("dms binary successfully updated")
		return nil
	}

	fmt.Printf("Found DMS configuration at %s\n", dmsPath)

	fmt.Println("\nThis will update:")
	fmt.Println("  1. The dms binary from GitHub releases")
	fmt.Println("  2. Dux Modular Shell configuration using git")
	if !confirmUpdate() {
		return errdefs.ErrUpdateCancelled
	}

	fmt.Println("\n=== Updating dms binary ===")
	if err := updateDMSBinary(); err != nil {
		fmt.Printf("Warning: Failed to update dms binary: %v\n", err)
		fmt.Println("Continuing with shell configuration update...")
	} else {
		fmt.Println("dms binary successfully updated")
	}

	fmt.Println("\n=== Updating DMS shell configuration ===")

	if err := os.Chdir(dmsPath); err != nil {
		return fmt.Errorf("failed to change to DMS directory: %w", err)
	}

	statusCmd := exec.Command("git", "status", "--porcelain")
	statusOutput, _ := statusCmd.Output()
	hasLocalChanges := len(strings.TrimSpace(string(statusOutput))) > 0

	currentRefCmd := exec.Command("git", "symbolic-ref", "-q", "HEAD")
	currentRefOutput, _ := currentRefCmd.Output()
	onBranch := len(currentRefOutput) > 0

	var currentTag string
	var currentBranch string

	if !onBranch {
		tagCmd := exec.Command("git", "describe", "--exact-match", "--tags", "HEAD")
		if tagOutput, err := tagCmd.Output(); err == nil {
			currentTag = strings.TrimSpace(string(tagOutput))
		}
	} else {
		branchCmd := exec.Command("git", "rev-parse", "--abbrev-ref", "HEAD")
		if branchOutput, err := branchCmd.Output(); err == nil {
			currentBranch = strings.TrimSpace(string(branchOutput))
		}
	}

	fmt.Println("Fetching latest changes...")
	fetchCmd := exec.Command("git", "fetch", "origin", "--tags", "--force")
	fetchCmd.Stdout = os.Stdout
	fetchCmd.Stderr = os.Stderr
	if err := fetchCmd.Run(); err != nil {
		return fmt.Errorf("failed to fetch changes: %w", err)
	}

	if err := updateSubmodules(); err != nil {
		return fmt.Errorf("failed to update submodules: %w", err)
	}

	if currentTag != "" {
		latestTagCmd := exec.Command("git", "tag", "-l", "v*", "--sort=-version:refname")
		latestTagOutput, err := latestTagCmd.Output()
		if err != nil {
			return fmt.Errorf("failed to get latest tag: %w", err)
		}

		tags := strings.Split(strings.TrimSpace(string(latestTagOutput)), "\n")
		if len(tags) == 0 || tags[0] == "" {
			return fmt.Errorf("no version tags found")
		}
		latestTag := tags[0]

		if latestTag == currentTag {
			fmt.Printf("Already on latest tag: %s\n", currentTag)
			return nil
		}

		fmt.Printf("Current tag: %s\n", currentTag)
		fmt.Printf("Latest tag: %s\n", latestTag)

		if hasLocalChanges {
			fmt.Println("\nWarning: You have local changes in your DMS configuration.")
			if offerReclone(dmsPath) {
				return nil
			}
			return errdefs.ErrUpdateCancelled
		}

		fmt.Printf("Updating to %s...\n", latestTag)
		checkoutCmd := exec.Command("git", "checkout", latestTag)
		checkoutCmd.Stdout = os.Stdout
		checkoutCmd.Stderr = os.Stderr
		if err := checkoutCmd.Run(); err != nil {
			fmt.Printf("Error: Failed to checkout %s: %v\n", latestTag, err)
			if offerReclone(dmsPath) {
				return nil
			}
			return fmt.Errorf("update cancelled")
		}

		if err := updateSubmodules(); err != nil {
			return fmt.Errorf("failed to update submodules: %w", err)
		}

		fmt.Printf("\nUpdate complete! Updated from %s to %s\n", currentTag, latestTag)
		return nil
	}

	if currentBranch == "" {
		currentBranch = "master"
	}

	fmt.Printf("Current branch: %s\n", currentBranch)

	if hasLocalChanges {
		fmt.Println("\nWarning: You have local changes in your DMS configuration.")
		if offerReclone(dmsPath) {
			return nil
		}
		return errdefs.ErrUpdateCancelled
	}

	pullCmd := exec.Command("git", "pull", "origin", currentBranch)
	pullCmd.Stdout = os.Stdout
	pullCmd.Stderr = os.Stderr
	if err := pullCmd.Run(); err != nil {
		fmt.Printf("Error: Failed to pull latest changes: %v\n", err)
		if offerReclone(dmsPath) {
			return nil
		}
		return fmt.Errorf("update cancelled")
	}

	if err := updateSubmodules(); err != nil {
		return fmt.Errorf("failed to update submodules: %w", err)
	}

	fmt.Println("\nUpdate complete!")
	return nil
}

func updateSubmodules() error {
	submoduleCmd := exec.Command("git", "submodule", "update", "--init", "--recursive")
	submoduleCmd.Stdout = os.Stdout
	submoduleCmd.Stderr = os.Stderr
	return submoduleCmd.Run()
}

func offerReclone(dmsPath string) bool {
	fmt.Println("\nWould you like to backup and re-clone the repository? (y/N): ")
	reader := bufio.NewReader(os.Stdin)
	response, err := reader.ReadString('\n')
	if err != nil || !strings.HasPrefix(strings.ToLower(strings.TrimSpace(response)), "y") {
		return false
	}

	timestamp := time.Now().Unix()
	backupPath := fmt.Sprintf("%s.backup-%d", dmsPath, timestamp)

	fmt.Printf("Backing up current directory to %s...\n", backupPath)
	if err := os.Rename(dmsPath, backupPath); err != nil {
		fmt.Printf("Error: Failed to backup directory: %v\n", err)
		return false
	}

	fmt.Println("Cloning fresh copy...")
	cloneCmd := exec.Command("git", "clone", "--recurse-submodules", "https://github.com/duxlabs-dev/dux-shell.git", dmsPath)
	cloneCmd.Stdout = os.Stdout
	cloneCmd.Stderr = os.Stderr
	if err := cloneCmd.Run(); err != nil {
		fmt.Printf("Error: Failed to clone repository: %v\n", err)
		fmt.Printf("Restoring backup...\n")
		os.Rename(backupPath, dmsPath)
		return false
	}

	fmt.Printf("Successfully re-cloned repository (backup at %s)\n", backupPath)
	return true
}

func confirmUpdate() bool {
	fmt.Print("Do you want to proceed with the update? (y/N): ")
	reader := bufio.NewReader(os.Stdin)
	response, err := reader.ReadString('\n')
	if err != nil {
		fmt.Printf("Error reading input: %v\n", err)
		return false
	}
	response = strings.TrimSpace(strings.ToLower(response))
	return response == "y" || response == "yes"
}

func updateDMSBinary() error {
	arch := ""
	switch strings.ToLower(os.Getenv("HOSTTYPE")) {
	case "x86_64", "amd64":
		arch = "amd64"
	case "aarch64", "arm64":
		arch = "arm64"
	default:
		cmd := exec.Command("uname", "-m")
		output, err := cmd.Output()
		if err != nil {
			return fmt.Errorf("failed to detect architecture: %w", err)
		}
		archStr := strings.TrimSpace(string(output))
		switch archStr {
		case "x86_64":
			arch = "amd64"
		case "aarch64":
			arch = "arm64"
		default:
			return fmt.Errorf("unsupported architecture: %s", archStr)
		}
	}

	fmt.Println("Fetching latest release version...")
	version, err := netfetch.LatestReleaseTag(context.Background())
	if err != nil {
		return fmt.Errorf("failed to fetch latest release: %w", err)
	}

	fmt.Printf("Latest version: %s\n", version)

	tempDir, err := os.MkdirTemp("", "dms-update-*")
	if err != nil {
		return fmt.Errorf("failed to create temp directory: %w", err)
	}
	defer os.RemoveAll(tempDir)

	binaryURL := fmt.Sprintf("https://github.com/duxlabs-dev/dux-shell/releases/download/%s/dms-cli-%s.gz", version, arch)
	checksumURL := fmt.Sprintf("https://github.com/duxlabs-dev/dux-shell/releases/download/%s/dms-cli-%s.gz.sha256", version, arch)

	binaryPath := filepath.Join(tempDir, "dms.gz")
	checksumPath := filepath.Join(tempDir, "dms.gz.sha256")

	fmt.Println("Downloading dms binary...")
	if err := netfetch.ToFile(context.Background(), binaryURL, netfetch.Options{Timeout: 5 * time.Minute}, binaryPath); err != nil {
		return fmt.Errorf("failed to download binary: %w", err)
	}

	fmt.Println("Downloading checksum...")
	if err := netfetch.ToFile(context.Background(), checksumURL, netfetch.Options{Timeout: 30 * time.Second}, checksumPath); err != nil {
		return fmt.Errorf("failed to download checksum: %w", err)
	}

	fmt.Println("Verifying checksum...")
	checksumData, err := os.ReadFile(checksumPath)
	if err != nil {
		return fmt.Errorf("failed to read checksum file: %w", err)
	}
	if err := verifyChecksum(binaryPath, checksumData); err != nil {
		return err
	}

	fmt.Println("Decompressing binary...")
	decompressCmd := exec.Command("gunzip", binaryPath)
	if err := decompressCmd.Run(); err != nil {
		return fmt.Errorf("failed to decompress binary: %w", err)
	}

	decompressedPath := filepath.Join(tempDir, "dms")

	if err := os.Chmod(decompressedPath, 0o755); err != nil {
		return fmt.Errorf("failed to make binary executable: %w", err)
	}

	currentPath, err := exec.LookPath("dms")
	if err != nil {
		return fmt.Errorf("could not find current dms binary: %w", err)
	}

	fmt.Printf("Installing to %s...\n", currentPath)

	if err := privesc.Run(context.Background(), "", "install", "-m", "0755", decompressedPath, currentPath); err != nil {
		return fmt.Errorf("failed to replace binary: %w", err)
	}

	return nil
}

func verifyChecksum(path string, checksumData []byte) error {
	fields := strings.Fields(string(checksumData))
	if len(fields) == 0 {
		return errors.New("checksum file is empty")
	}
	expected := strings.ToLower(fields[0])

	f, err := os.Open(path)
	if err != nil {
		return fmt.Errorf("failed to calculate checksum: %w", err)
	}
	defer f.Close()
	h := sha256.New()
	if _, err := io.Copy(h, f); err != nil {
		return fmt.Errorf("failed to calculate checksum: %w", err)
	}
	actual := hex.EncodeToString(h.Sum(nil))

	if expected != actual {
		return fmt.Errorf("checksum verification failed\nExpected: %s\nGot: %s", expected, actual)
	}
	return nil
}
