package matugen

import (
	"bufio"
	"context"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
)

const (
	NoctaliaOfficialRepo  = "https://github.com/noctalia-dev/noctalia-shell.git"
	NoctaliaCommunityRepo = "https://github.com/noctalia-dev/community-templates.git"
)

type NoctaliaTemplate struct {
	Key               string `json:"key"`
	ID                string `json:"id"`
	Name              string `json:"name"`
	Source            string `json:"source"`
	Category          string `json:"category"`
	InputPath         string `json:"input_path"`
	OutputPath        string `json:"output_path"`
	OutputPathDynamic string `json:"output_path_dynamic,omitempty"`
	PostHook          string `json:"post_hook,omitempty"`
	UndoHook          string `json:"undo_hook,omitempty"`
	TemplateDir       string `json:"template_dir"`
	Enabled           bool   `json:"enabled"`
}

func NoctaliaDataRoot() (string, error) {
	home, err := os.UserHomeDir()
	if err != nil {
		return "", err
	}
	if xdg := strings.TrimSpace(os.Getenv("XDG_DATA_HOME")); xdg != "" {
		return filepath.Join(xdg, "dumbshell"), nil
	}
	return filepath.Join(home, ".local", "share", "dumbshell"), nil
}

func NoctaliaMatugenDropInDir() (string, error) {
	home, err := os.UserHomeDir()
	if err != nil {
		return "", err
	}
	cfg := strings.TrimSpace(os.Getenv("XDG_CONFIG_HOME"))
	if cfg == "" {
		cfg = filepath.Join(home, ".config")
	}
	return filepath.Join(cfg, "matugen", "dms", "configs"), nil
}

func dropInFilename(source, id string) string {
	safe := strings.NewReplacer("/", "_", " ", "_", ".", "_").Replace(id)
	return fmt.Sprintf("noctalia-%s-%s.toml", source, safe)
}

func SyncNoctaliaTemplates(ctx context.Context) (officialCount, communityCount int, err error) {
	root, err := NoctaliaDataRoot()
	if err != nil {
		return 0, 0, err
	}
	if err := os.MkdirAll(root, 0o755); err != nil {
		return 0, 0, err
	}

	officialDir := filepath.Join(root, "official-templates")
	if err := syncOfficialRepo(ctx, officialDir); err != nil {
		return 0, 0, fmt.Errorf("sync official templates: %w", err)
	}

	communityDir := filepath.Join(root, "community-templates")
	if err := syncCommunityRepo(ctx, communityDir); err != nil {
		return 0, 0, fmt.Errorf("sync community templates: %w", err)
	}

	all, err := ListNoctaliaTemplates()
	if err != nil {
		return 0, 0, err
	}
	for _, t := range all {
		if t.Source == "official" {
			officialCount++
		} else {
			communityCount++
		}
	}
	return officialCount, communityCount, nil
}

func syncOfficialRepo(ctx context.Context, dir string) error {
	if _, err := os.Stat(filepath.Join(dir, ".git")); err == nil {
		cmd := exec.CommandContext(ctx, "git", "-C", dir, "pull", "--ff-only")
		if out, err := cmd.CombinedOutput(); err != nil {
			return fmt.Errorf("%v: %s", err, strings.TrimSpace(string(out)))
		}
		return nil
	}
	_ = os.RemoveAll(dir)
	steps := [][]string{
		{"git", "clone", "--depth", "1", "--filter=blob:none", "--sparse", NoctaliaOfficialRepo, dir},
		{"git", "-C", dir, "sparse-checkout", "set", "assets/templates"},
	}
	for _, step := range steps {
		cmd := exec.CommandContext(ctx, step[0], step[1:]...)
		if out, err := cmd.CombinedOutput(); err != nil {
			return fmt.Errorf("%s: %v: %s", strings.Join(step, " "), err, strings.TrimSpace(string(out)))
		}
	}
	return nil
}

func syncCommunityRepo(ctx context.Context, dir string) error {
	if _, err := os.Stat(filepath.Join(dir, ".git")); err == nil {
		cmd := exec.CommandContext(ctx, "git", "-C", dir, "pull", "--ff-only")
		if out, err := cmd.CombinedOutput(); err != nil {
			return fmt.Errorf("%v: %s", err, strings.TrimSpace(string(out)))
		}
		return nil
	}
	_ = os.RemoveAll(dir)
	cmd := exec.CommandContext(ctx, "git", "clone", "--depth", "1", NoctaliaCommunityRepo, dir)
	if out, err := cmd.CombinedOutput(); err != nil {
		return fmt.Errorf("%v: %s", err, strings.TrimSpace(string(out)))
	}
	return nil
}

func parseNoctaliaTOML(path, source, baseDir string) ([]NoctaliaTemplate, error) {
	f, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer f.Close()

	catalog := map[string]map[string]string{}
	templates := map[string]map[string]string{}
	var order []string
	seen := map[string]bool{}

	var sectionKind, sectionID string
	scanner := bufio.NewScanner(f)
	for scanner.Scan() {
		line := strings.TrimSpace(scanner.Text())
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		if strings.HasPrefix(line, "[") && strings.HasSuffix(line, "]") {
			sec := strings.TrimSpace(line[1 : len(line)-1])
			sectionKind, sectionID = "", ""
			if strings.HasPrefix(sec, "catalog.") {
				sectionKind = "catalog"
				sectionID = strings.TrimSpace(strings.TrimPrefix(sec, "catalog."))
				if catalog[sectionID] == nil {
					catalog[sectionID] = map[string]string{}
				}
			} else if strings.HasPrefix(sec, "templates.") {
				sectionKind = "templates"
				sectionID = strings.TrimSpace(strings.TrimPrefix(sec, "templates."))
				if templates[sectionID] == nil {
					templates[sectionID] = map[string]string{}
				}
				if !seen[sectionID] {
					seen[sectionID] = true
					order = append(order, sectionID)
				}
			}
			continue
		}
		if sectionKind == "" || sectionID == "" {
			continue
		}
		eq := strings.IndexByte(line, '=')
		if eq <= 0 {
			continue
		}
		k := strings.TrimSpace(line[:eq])
		v := parseTOMLStringValue(strings.TrimSpace(line[eq+1:]))
		if sectionKind == "catalog" {
			catalog[sectionID][k] = v
		} else {
			templates[sectionID][k] = v
		}
	}
	if err := scanner.Err(); err != nil {
		return nil, err
	}

	var out []NoctaliaTemplate
	for _, id := range order {
		t := templates[id]
		inPath := t["input_path"]
		if inPath == "" {
			continue
		}
		if !filepath.IsAbs(inPath) {
			inPath = filepath.Clean(filepath.Join(baseDir, inPath))
		}
		cat := catalog[id]
		name := cat["name"]
		if name == "" {
			name = id
		}
		category := cat["category"]
		if category == "" {
			category = "misc"
		}
		out = append(out, NoctaliaTemplate{
			Key:               source + ":" + id,
			ID:                id,
			Name:              name,
			Source:            source,
			Category:          category,
			InputPath:         inPath,
			OutputPath:        t["output_path"],
			OutputPathDynamic: t["output_path_dynamic"],
			PostHook:          t["post_hook"],
			UndoHook:          t["undo_hook"],
			TemplateDir:       baseDir,
		})
	}
	return out, nil
}

func parseTOMLStringValue(raw string) string {
	// Strip trailing comment outside quotes
	if len(raw) >= 2 && raw[0] == '"' {
		if u, err := strconv.Unquote(stripInlineComment(raw, '"')); err == nil {
			return u
		}
	}
	if len(raw) >= 2 && raw[0] == '\'' {
		s := stripInlineComment(raw, '\'')
		if len(s) >= 2 && s[0] == '\'' && s[len(s)-1] == '\'' {
			return s[1 : len(s)-1]
		}
	}
	return raw
}

func stripInlineComment(s string, quote byte) string {
	escaped := false
	for i := 1; i < len(s); i++ {
		if quote == '"' && s[i] == '\\' && !escaped {
			escaped = true
			continue
		}
		if s[i] == quote && !escaped {
			return s[:i+1]
		}
		escaped = false
	}
	return s
}

func ListNoctaliaTemplates() ([]NoctaliaTemplate, error) {
	root, err := NoctaliaDataRoot()
	if err != nil {
		return nil, err
	}
	dropInDir, err := NoctaliaMatugenDropInDir()
	if err != nil {
		return nil, err
	}

	var all []NoctaliaTemplate

	// 1. Official templates (builtin.toml)
	officialBase := filepath.Join(root, "official-templates", "assets", "templates")
	builtinPath := filepath.Join(officialBase, "builtin.toml")
	if _, err := os.Stat(builtinPath); err == nil {
		if items, err := parseNoctaliaTOML(builtinPath, "official", officialBase); err == nil {
			all = append(all, items...)
		}
	}

	// 2. Community templates (<app>/template.toml)
	communityBase := filepath.Join(root, "community-templates")
	if entries, err := os.ReadDir(communityBase); err == nil {
		for _, entry := range entries {
			if !entry.IsDir() || strings.HasPrefix(entry.Name(), ".") {
				continue
			}
			tDir := filepath.Join(communityBase, entry.Name())
			tPath := filepath.Join(tDir, "template.toml")
			if _, err := os.Stat(tPath); err == nil {
				if items, err := parseNoctaliaTOML(tPath, "community", tDir); err == nil {
					all = append(all, items...)
				}
			}
		}
	}

	for i := range all {
		dropFile := filepath.Join(dropInDir, dropInFilename(all[i].Source, all[i].ID))
		if _, err := os.Stat(dropFile); err == nil {
			all[i].Enabled = true
		}
	}

	sort.Slice(all, func(i, j int) bool {
		if all[i].Source != all[j].Source {
			return all[i].Source == "official"
		}
		return strings.ToLower(all[i].Name) < strings.ToLower(all[j].Name)
	})
	return all, nil
}

func findNoctaliaTemplate(keyOrID string) (*NoctaliaTemplate, error) {
	all, err := ListNoctaliaTemplates()
	if err != nil {
		return nil, err
	}
	q := strings.TrimSpace(keyOrID)
	for i := range all {
		if all[i].Key == q {
			return &all[i], nil
		}
	}
	for i := range all {
		if all[i].ID == q {
			return &all[i], nil
		}
	}
	return nil, fmt.Errorf("noctalia template %q not found (run 'dumbshell matugen noctalia sync' first)", keyOrID)
}

func expandNoctaliaPath(raw, templateDir string) string {
	home, _ := os.UserHomeDir()
	xdgCfg := strings.TrimSpace(os.Getenv("XDG_CONFIG_HOME"))
	if xdgCfg == "" {
		xdgCfg = filepath.Join(home, ".config")
	}
	xdgData := strings.TrimSpace(os.Getenv("XDG_DATA_HOME"))
	if xdgData == "" {
		xdgData = filepath.Join(home, ".local", "share")
	}
	xdgCache := strings.TrimSpace(os.Getenv("XDG_CACHE_HOME"))
	if xdgCache == "" {
		xdgCache = filepath.Join(home, ".cache")
	}
	s := strings.NewReplacer(
		"{{ config_dir }}", templateDir,
		"{{config_dir}}", templateDir,
		"$XDG_CONFIG_HOME", xdgCfg,
		"${XDG_CONFIG_HOME}", xdgCfg,
		"$XDG_DATA_HOME", xdgData,
		"${XDG_DATA_HOME}", xdgData,
		"$XDG_CACHE_HOME", xdgCache,
		"${XDG_CACHE_HOME}", xdgCache,
		"$HOME", home,
		"${HOME}", home,
	).Replace(raw)
	if strings.HasPrefix(s, "~/") {
		s = filepath.Join(home, s[2:])
	}
	return s
}

func EnableNoctaliaTemplate(keyOrID string) (*NoctaliaTemplate, string, error) {
	tmpl, err := findNoctaliaTemplate(keyOrID)
	if err != nil {
		return nil, "", err
	}
	outPath := strings.TrimSpace(expandNoctaliaPath(tmpl.OutputPath, tmpl.TemplateDir))
	if outPath == "" && tmpl.OutputPathDynamic != "" {
		dynCmd := expandNoctaliaPath(tmpl.OutputPathDynamic, tmpl.TemplateDir)
		out, err := exec.Command("sh", "-c", dynCmd).Output()
		if err != nil {
			return nil, "", fmt.Errorf("resolve dynamic output_path for %s: %w", tmpl.Key, err)
		}
		outPath = strings.TrimSpace(expandNoctaliaPath(string(out), tmpl.TemplateDir))
	}
	if outPath == "" {
		return nil, "", fmt.Errorf("template %s has no output_path", tmpl.Key)
	}
	if err := os.MkdirAll(filepath.Dir(outPath), 0o755); err != nil {
		return nil, "", fmt.Errorf("create output dir for %s: %w", tmpl.Key, err)
	}

	dropInDir, err := NoctaliaMatugenDropInDir()
	if err != nil {
		return nil, "", err
	}
	if err := os.MkdirAll(dropInDir, 0o755); err != nil {
		return nil, "", err
	}

	sectionID := strings.NewReplacer("-", "_", ".", "_", "/", "_").Replace(fmt.Sprintf("noctalia_%s_%s", tmpl.Source, tmpl.ID))
	var b strings.Builder
	fmt.Fprintf(&b, "# Managed by DumbShell (Noctalia %s template: %s)\n", tmpl.Source, tmpl.Name)
	fmt.Fprintf(&b, "[templates.%s]\n", sectionID)
	fmt.Fprintf(&b, "input_path = %s\n", strconv.Quote(tmpl.InputPath))
	fmt.Fprintf(&b, "output_path = %s\n", strconv.Quote(outPath))
	if tmpl.PostHook != "" {
		hook := expandNoctaliaPath(tmpl.PostHook, tmpl.TemplateDir)
		fmt.Fprintf(&b, "post_hook = %s\n", strconv.Quote(hook))
	}

	dropFile := filepath.Join(dropInDir, dropInFilename(tmpl.Source, tmpl.ID))
	if err := os.WriteFile(dropFile, []byte(b.String()), 0o644); err != nil {
		return nil, "", err
	}
	tmpl.Enabled = true
	tmpl.OutputPath = outPath
	return tmpl, dropFile, nil
}

func DisableNoctaliaTemplate(keyOrID string) (*NoctaliaTemplate, error) {
	tmpl, err := findNoctaliaTemplate(keyOrID)
	if err != nil {
		return nil, err
	}
	dropInDir, err := NoctaliaMatugenDropInDir()
	if err != nil {
		return nil, err
	}
	dropFile := filepath.Join(dropInDir, dropInFilename(tmpl.Source, tmpl.ID))
	_ = os.Remove(dropFile)
	if tmpl.UndoHook != "" {
		hook := expandNoctaliaPath(tmpl.UndoHook, tmpl.TemplateDir)
		_ = exec.Command("sh", "-c", hook).Run()
	}
	tmpl.Enabled = false
	return tmpl, nil
}
