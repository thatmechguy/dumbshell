package umbrielcfg

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestUmbrielRulesRoundTrip(t *testing.T) {
	tmp := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", tmp)
	t.Setenv("PATH", "") // skip external umbriel exec in unit test

	uDir := filepath.Join(tmp, "umbriel")
	if err := os.MkdirAll(uDir, 0o755); err != nil {
		t.Fatal(err)
	}
	baseCfg := `[include.optional]
files = ["outputs.toml", "dms/colors.toml"]

[keybinds]
"Mod+Return" = { action = "spawn ghostty", repeat = false }

[[layer_rule]]
match.namespace = "^(dms:|quickshell).*"
blur = true
blur_popups = true
`
	if err := os.WriteFile(filepath.Join(uDir, "config.toml"), []byte(baseCfg), 0o644); err != nil {
		t.Fatal(err)
	}

	noRepeat := false
	if err := SetKeybind(KeybindRule{
		Chord:           "Mod+Space",
		Action:          "spawn dumbshell ipc call spotlight toggle",
		Repeat:          &noRepeat,
		AllowWhenLocked: true,
	}); err != nil {
		t.Fatalf("SetKeybind: %v", err)
	}

	gap := 12
	if err := AddWorkspaceRule(WorkspaceRule{
		Name:       "code",
		LayoutMode: "dwindle",
		LayoutGap:  &gap,
		Persistent: true,
	}); err != nil {
		t.Fatalf("AddWorkspaceRule: %v", err)
	}

	alpha := 0.5
	if err := AddLayerRule(LayerRule{
		Namespace:       "^notifications$",
		Layer:           "overlay",
		Blur:            true,
		BlurIgnoreAlpha: &alpha,
		DimBehind:       true,
	}); err != nil {
		t.Fatalf("AddLayerRule: %v", err)
	}

	updatedBase, err := os.ReadFile(filepath.Join(uDir, "config.toml"))
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(updatedBase), `"dms/rules.toml"`) {
		t.Fatalf("expected config.toml to include dms/rules.toml, got:\n%s", string(updatedBase))
	}

	snap, err := ListRules()
	if err != nil {
		t.Fatalf("ListRules: %v", err)
	}
	if len(snap.Keybinds) != 2 {
		t.Fatalf("expected 2 keybinds, got %+v", snap.Keybinds)
	}
	if len(snap.Workspaces) != 1 || snap.Workspaces[0].Name != "code" || !snap.Workspaces[0].Editable {
		t.Fatalf("unexpected workspaces: %+v", snap.Workspaces)
	}
	if len(snap.Layers) != 2 {
		t.Fatalf("expected 2 layer rules, got %+v", snap.Layers)
	}

	if err := DeleteKeybind("Mod+Space"); err != nil {
		t.Fatalf("DeleteKeybind: %v", err)
	}
	if err := DeleteWorkspaceRule(0); err != nil {
		t.Fatalf("DeleteWorkspaceRule: %v", err)
	}
	if err := DeleteLayerRule(0); err != nil {
		t.Fatalf("DeleteLayerRule: %v", err)
	}

	snap2, err := ListRules()
	if err != nil {
		t.Fatalf("ListRules after delete: %v", err)
	}
	if len(snap2.Keybinds) != 1 || len(snap2.Workspaces) != 0 || len(snap2.Layers) != 1 {
		t.Fatalf("unexpected snapshot after delete: %+v", snap2)
	}
}
