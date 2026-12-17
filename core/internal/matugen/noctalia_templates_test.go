package matugen

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestParseAndEnableNoctaliaTemplate(t *testing.T) {
	tmp := t.TempDir()
	t.Setenv("XDG_DATA_HOME", filepath.Join(tmp, "data"))
	t.Setenv("XDG_CONFIG_HOME", filepath.Join(tmp, "config"))

	commDir := filepath.Join(tmp, "data", "dumbshell", "community-templates", "fastfetch")
	if err := os.MkdirAll(commDir, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(commDir, "fastfetch-colors.jsonc"), []byte(`{"color":"{{colors.primary.default.hex}}"}`), 0o644); err != nil {
		t.Fatal(err)
	}
	toml := `
[catalog.fastfetch]
name = "Fastfetch"
category = "misc"

[templates.fastfetch]
input_path = "fastfetch-colors.jsonc"
output_path = "$XDG_CONFIG_HOME/fastfetch/themes/noctalia.jsonc"
post_hook = "bash '{{ config_dir }}/apply.sh'"
`
	if err := os.WriteFile(filepath.Join(commDir, "template.toml"), []byte(toml), 0o644); err != nil {
		t.Fatal(err)
	}

	items, err := ListNoctaliaTemplates()
	if err != nil {
		t.Fatalf("ListNoctaliaTemplates: %v", err)
	}
	if len(items) != 1 || items[0].Key != "community:fastfetch" || items[0].Enabled {
		t.Fatalf("unexpected items: %+v", items)
	}

	tmpl, dropFile, err := EnableNoctaliaTemplate("community:fastfetch")
	if err != nil {
		t.Fatalf("EnableNoctaliaTemplate: %v", err)
	}
	if !tmpl.Enabled {
		t.Fatalf("expected enabled=true")
	}
	content, err := os.ReadFile(dropFile)
	if err != nil {
		t.Fatalf("read dropFile: %v", err)
	}
	s := string(content)
	if !strings.Contains(s, "[templates.noctalia_community_fastfetch]") ||
		!strings.Contains(s, filepath.Join(tmp, "config", "fastfetch", "themes", "noctalia.jsonc")) ||
		!strings.Contains(s, filepath.Join(commDir, "apply.sh")) {
		t.Fatalf("unexpected drop-in content:\n%s", s)
	}

	if _, err := DisableNoctaliaTemplate("community:fastfetch"); err != nil {
		t.Fatalf("DisableNoctaliaTemplate: %v", err)
	}
	if _, err := os.Stat(dropFile); !os.IsNotExist(err) {
		t.Fatalf("expected dropFile to be removed")
	}
}
