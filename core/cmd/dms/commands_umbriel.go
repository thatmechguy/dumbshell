package main

import (
	"encoding/json"
	"fmt"
	"os"

	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/duxlabs-dev/dux-shell/core/internal/umbrielcfg"
	"github.com/spf13/cobra"
)

var (
	umbrielRulesJSON bool

	kbChord           string
	kbAction          string
	kbNoRepeat        bool
	kbAllowWhenLocked bool
	kbSubmap          string

	wsName       string
	wsOutput     string
	wsLayoutMode string
	wsLayoutGap  int
	wsPersistent bool
	wsDeleteIdx  int

	lrNamespace       string
	lrLayer           string
	lrBlur            bool
	lrBlurPopups      bool
	lrBlurOptimized   bool
	lrBlurIgnoreAlpha float64
	lrBlockCapture    bool
	lrDimBehind       bool
	lrDeleteIdx       int
)

var umbrielCmd = &cobra.Command{
	Use:   "umbriel",
	Short: "Manage Umbriel compositor rules and keybinds",
}

var umbrielRulesCmd = &cobra.Command{
	Use:   "rules",
	Short: "Inspect and edit Umbriel keybinds, workspace rules, and layer rules",
}

var umbrielRulesListCmd = &cobra.Command{
	Use:   "list",
	Short: "List all Umbriel keybinds, workspace rules, and layer rules",
	Run: func(cmd *cobra.Command, args []string) {
		snap, err := umbrielcfg.ListRules()
		if err != nil {
			log.Fatalf("Failed to list Umbriel rules: %v", err)
		}
		if umbrielRulesJSON {
			if err := json.NewEncoder(os.Stdout).Encode(snap); err != nil {
				log.Fatalf("Failed to encode JSON: %v", err)
			}
			return
		}
		fmt.Printf("Keybinds: %d, Workspace rules: %d, Layer rules: %d\n",
			len(snap.Keybinds), len(snap.Workspaces), len(snap.Layers))
	},
}

var umbrielKeybindCmd = &cobra.Command{Use: "keybind", Short: "Manage Umbriel keybinds"}
var umbrielKeybindSetCmd = &cobra.Command{
	Use:   "set",
	Short: "Add or override an Umbriel keybind in dms/rules.toml",
	Run: func(cmd *cobra.Command, args []string) {
		if kbChord == "" || kbAction == "" {
			log.Fatal("--chord and --action are required")
		}
		rule := umbrielcfg.KeybindRule{
			Chord:           kbChord,
			Action:          kbAction,
			AllowWhenLocked: kbAllowWhenLocked,
			Submap:          kbSubmap,
			Source:          "dms/rules.toml",
			Editable:        true,
		}
		if kbNoRepeat {
			f := false
			rule.Repeat = &f
		}
		if err := umbrielcfg.SetKeybind(rule); err != nil {
			log.Fatalf("Failed to save keybind: %v", err)
		}
		fmt.Printf("Saved keybind %q -> %q\n", kbChord, kbAction)
	},
}
var umbrielKeybindDeleteCmd = &cobra.Command{
	Use:   "delete",
	Short: "Delete a managed Umbriel keybind from dms/rules.toml",
	Run: func(cmd *cobra.Command, args []string) {
		if kbChord == "" {
			log.Fatal("--chord is required")
		}
		if err := umbrielcfg.DeleteKeybind(kbChord); err != nil {
			log.Fatalf("Failed to delete keybind: %v", err)
		}
		fmt.Printf("Deleted keybind %q\n", kbChord)
	},
}

var umbrielWorkspaceCmd = &cobra.Command{Use: "workspace", Short: "Manage Umbriel workspace rules"}
var umbrielWorkspaceAddCmd = &cobra.Command{
	Use:   "add",
	Short: "Add a [[workspace]] rule to dms/rules.toml",
	Run: func(cmd *cobra.Command, args []string) {
		if wsName == "" {
			log.Fatal("--name is required")
		}
		rule := umbrielcfg.WorkspaceRule{
			Name:       wsName,
			Output:     wsOutput,
			LayoutMode: wsLayoutMode,
			Persistent: wsPersistent,
			Source:     "dms/rules.toml",
			Editable:   true,
		}
		if wsLayoutGap >= 0 {
			g := wsLayoutGap
			rule.LayoutGap = &g
		}
		if err := umbrielcfg.AddWorkspaceRule(rule); err != nil {
			log.Fatalf("Failed to add workspace rule: %v", err)
		}
		fmt.Printf("Added workspace rule %q\n", wsName)
	},
}
var umbrielWorkspaceDeleteCmd = &cobra.Command{
	Use:   "delete",
	Short: "Delete a managed [[workspace]] rule by index",
	Run: func(cmd *cobra.Command, args []string) {
		if err := umbrielcfg.DeleteWorkspaceRule(wsDeleteIdx); err != nil {
			log.Fatalf("Failed to delete workspace rule: %v", err)
		}
		fmt.Printf("Deleted workspace rule #%d\n", wsDeleteIdx)
	},
}

var umbrielLayerCmd = &cobra.Command{Use: "layer", Short: "Manage Umbriel layer rules"}
var umbrielLayerAddCmd = &cobra.Command{
	Use:   "add",
	Short: "Add a [[layer_rule]] entry to dms/rules.toml",
	Run: func(cmd *cobra.Command, args []string) {
		if lrNamespace == "" && lrLayer == "" {
			log.Fatal("--namespace or --layer is required")
		}
		rule := umbrielcfg.LayerRule{
			Namespace:    lrNamespace,
			Layer:        lrLayer,
			Blur:         lrBlur,
			BlurPopups:   lrBlurPopups,
			BlockCapture: lrBlockCapture,
			DimBehind:    lrDimBehind,
			Source:       "dms/rules.toml",
			Editable:     true,
		}
		if cmd.Flags().Changed("blur-optimized") {
			b := lrBlurOptimized
			rule.BlurOptimized = &b
		}
		if lrBlurIgnoreAlpha >= 0 {
			a := lrBlurIgnoreAlpha
			rule.BlurIgnoreAlpha = &a
		}
		if err := umbrielcfg.AddLayerRule(rule); err != nil {
			log.Fatalf("Failed to add layer rule: %v", err)
		}
		fmt.Printf("Added layer rule for %q\n", lrNamespace)
	},
}
var umbrielLayerDeleteCmd = &cobra.Command{
	Use:   "delete",
	Short: "Delete a managed [[layer_rule]] entry by index",
	Run: func(cmd *cobra.Command, args []string) {
		if err := umbrielcfg.DeleteLayerRule(lrDeleteIdx); err != nil {
			log.Fatalf("Failed to delete layer rule: %v", err)
		}
		fmt.Printf("Deleted layer rule #%d\n", lrDeleteIdx)
	},
}

func init() {
	umbrielRulesListCmd.Flags().BoolVar(&umbrielRulesJSON, "json", false, "Output rules as JSON")

	umbrielKeybindSetCmd.Flags().StringVar(&kbChord, "chord", "", "Keybind chord (e.g. Mod+Space)")
	umbrielKeybindSetCmd.Flags().StringVar(&kbAction, "action", "", "Umbriel action (e.g. spawn ghostty)")
	umbrielKeybindSetCmd.Flags().BoolVar(&kbNoRepeat, "no-repeat", false, "Disable key repeat")
	umbrielKeybindSetCmd.Flags().BoolVar(&kbAllowWhenLocked, "allow-when-locked", false, "Allow keybind while screen is locked")
	umbrielKeybindSetCmd.Flags().StringVar(&kbSubmap, "submap", "", "Optional submap name")
	umbrielKeybindDeleteCmd.Flags().StringVar(&kbChord, "chord", "", "Keybind chord to delete")

	umbrielWorkspaceAddCmd.Flags().StringVar(&wsName, "name", "", "Workspace name")
	umbrielWorkspaceAddCmd.Flags().StringVar(&wsOutput, "output", "", "Target output (e.g. eDP-1)")
	umbrielWorkspaceAddCmd.Flags().StringVar(&wsLayoutMode, "layout-mode", "", "Layout mode (scrolling, dwindle, master, stacking)")
	umbrielWorkspaceAddCmd.Flags().IntVar(&wsLayoutGap, "layout-gap", -1, "Optional gap override in pixels")
	umbrielWorkspaceAddCmd.Flags().BoolVar(&wsPersistent, "persistent", false, "Keep workspace persistent")
	umbrielWorkspaceDeleteCmd.Flags().IntVar(&wsDeleteIdx, "index", -1, "Managed workspace rule index")

	umbrielLayerAddCmd.Flags().StringVar(&lrNamespace, "namespace", "", "Layer namespace regex")
	umbrielLayerAddCmd.Flags().StringVar(&lrLayer, "layer", "", "Layer shell level (background, bottom, top, overlay)")
	umbrielLayerAddCmd.Flags().BoolVar(&lrBlur, "blur", true, "Enable backdrop blur")
	umbrielLayerAddCmd.Flags().BoolVar(&lrBlurPopups, "blur-popups", false, "Enable blur for popups")
	umbrielLayerAddCmd.Flags().BoolVar(&lrBlurOptimized, "blur-optimized", false, "Use optimized blur")
	umbrielLayerAddCmd.Flags().Float64Var(&lrBlurIgnoreAlpha, "blur-ignore-alpha", -1, "Ignore alpha threshold (0.0-1.0)")
	umbrielLayerAddCmd.Flags().BoolVar(&lrBlockCapture, "block-capture", false, "Block screen capture")
	umbrielLayerAddCmd.Flags().BoolVar(&lrDimBehind, "dim-behind", false, "Dim behind layer")
	umbrielLayerDeleteCmd.Flags().IntVar(&lrDeleteIdx, "index", -1, "Managed layer rule index")

	umbrielKeybindCmd.AddCommand(umbrielKeybindSetCmd, umbrielKeybindDeleteCmd)
	umbrielWorkspaceCmd.AddCommand(umbrielWorkspaceAddCmd, umbrielWorkspaceDeleteCmd)
	umbrielLayerCmd.AddCommand(umbrielLayerAddCmd, umbrielLayerDeleteCmd)
	umbrielRulesCmd.AddCommand(umbrielRulesListCmd, umbrielKeybindCmd, umbrielWorkspaceCmd, umbrielLayerCmd)
	umbrielCmd.AddCommand(umbrielRulesCmd)
	rootCmd.AddCommand(umbrielCmd)
}
