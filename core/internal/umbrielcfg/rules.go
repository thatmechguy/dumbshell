package umbrielcfg

import (
	"bufio"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
)

type KeybindRule struct {
	Chord           string `json:"chord"`
	Action          string `json:"action"`
	Repeat          *bool  `json:"repeat,omitempty"`
	AllowWhenLocked bool   `json:"allow_when_locked,omitempty"`
	Release         bool   `json:"release,omitempty"`
	Submap          string `json:"submap,omitempty"`
	Source          string `json:"source"`
	Editable        bool   `json:"editable"`
}

type WorkspaceRule struct {
	Index      int    `json:"index"`
	Name       string `json:"name"`
	Output     string `json:"output,omitempty"`
	LayoutMode string `json:"layout_mode,omitempty"`
	LayoutGap  *int   `json:"layout_gap,omitempty"`
	Persistent bool   `json:"persistent,omitempty"`
	Source     string `json:"source"`
	Editable   bool   `json:"editable"`
}

type LayerRule struct {
	Index           int      `json:"index"`
	Namespace       string   `json:"namespace"`
	Layer           string   `json:"layer,omitempty"`
	Blur            bool     `json:"blur"`
	BlurPopups      bool     `json:"blur_popups,omitempty"`
	BlurOptimized   *bool    `json:"blur_optimized,omitempty"`
	BlurIgnoreAlpha *float64 `json:"blur_ignore_alpha,omitempty"`
	BlockCapture    bool     `json:"block_capture,omitempty"`
	DimBehind       bool     `json:"dim_behind,omitempty"`
	Source          string   `json:"source"`
	Editable        bool     `json:"editable"`
}

type RulesSnapshot struct {
	Keybinds   []KeybindRule   `json:"keybinds"`
	Workspaces []WorkspaceRule `json:"workspaces"`
	Layers     []LayerRule     `json:"layers"`
	ConfigPath string          `json:"config_path"`
	RulesPath  string          `json:"rules_path"`
}

func ConfigDir() (string, error) {
	if xdg := strings.TrimSpace(os.Getenv("XDG_CONFIG_HOME")); xdg != "" {
		return filepath.Join(xdg, "umbriel"), nil
	}
	home, err := os.UserHomeDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(home, ".config", "umbriel"), nil
}

func MainConfigPath() (string, error) {
	dir, err := ConfigDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(dir, "config.toml"), nil
}

func ManagedRulesPath() (string, error) {
	dir, err := ConfigDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(dir, "dms", "rules.toml"), nil
}

// EnsureRulesInclude makes sure "dms/rules.toml" is included in [include.optional] of config.toml.
func EnsureRulesInclude() error {
	cfgPath, err := MainConfigPath()
	if err != nil {
		return err
	}
	data, err := os.ReadFile(cfgPath)
	if err != nil {
		if os.IsNotExist(err) {
			return nil
		}
		return err
	}
	text := string(data)
	if strings.Contains(text, `"dms/rules.toml"`) || strings.Contains(text, `'dms/rules.toml'`) {
		return nil
	}

	lines := strings.Split(text, "\n")
	inOpt := false
	updated := false
	for i, line := range lines {
		trimmed := strings.TrimSpace(line)
		if strings.HasPrefix(trimmed, "[") && strings.HasSuffix(trimmed, "]") {
			inOpt = trimmed == "[include.optional]"
			continue
		}
		if inOpt && strings.HasPrefix(trimmed, "files") && strings.Contains(trimmed, "[") && strings.Contains(trimmed, "]") {
			idx := strings.LastIndex(line, "]")
			before := strings.TrimSpace(line[:idx])
			if strings.HasSuffix(before, "[") {
				lines[i] = line[:idx] + `"dms/rules.toml"` + line[idx:]
			} else {
				lines[i] = line[:idx] + `, "dms/rules.toml"` + line[idx:]
			}
			updated = true
			break
		}
	}
	if !updated {
		text = "[include.optional]\nfiles = [\"dms/rules.toml\"]\n\n" + text
	} else {
		text = strings.Join(lines, "\n")
	}
	return os.WriteFile(cfgPath, []byte(text), 0o644)
}

func parseFile(path, source string, editable bool) (keybinds []KeybindRule, workspaces []WorkspaceRule, layers []LayerRule, err error) {
	f, err := os.Open(path)
	if err != nil {
		if os.IsNotExist(err) {
			return nil, nil, nil, nil
		}
		return nil, nil, nil, err
	}
	defer f.Close()

	var section string
	var curWS *WorkspaceRule
	var curLayer *LayerRule
	wsIdx := 0
	layerIdx := 0

	flush := func() {
		if curWS != nil {
			workspaces = append(workspaces, *curWS)
			curWS = nil
		}
		if curLayer != nil {
			layers = append(layers, *curLayer)
			curLayer = nil
		}
	}

	scanner := bufio.NewScanner(f)
	for scanner.Scan() {
		raw := strings.TrimSpace(scanner.Text())
		if raw == "" || strings.HasPrefix(raw, "#") {
			continue
		}
		if strings.HasPrefix(raw, "[[") && strings.HasSuffix(raw, "]]") {
			flush()
			sec := strings.TrimSpace(raw[2 : len(raw)-2])
			section = "[[" + sec + "]]"
			switch sec {
			case "workspace":
				curWS = &WorkspaceRule{Index: wsIdx, Source: source, Editable: editable}
				wsIdx++
			case "layer_rule":
				curLayer = &LayerRule{Index: layerIdx, Source: source, Editable: editable}
				layerIdx++
			}
			continue
		}
		if strings.HasPrefix(raw, "[") && strings.HasSuffix(raw, "]") {
			flush()
			section = strings.TrimSpace(raw[1 : len(raw)-1])
			continue
		}

		eq := strings.IndexByte(raw, '=')
		if eq <= 0 {
			continue
		}
		k := strings.TrimSpace(raw[:eq])
		v := strings.TrimSpace(raw[eq+1:])

		switch section {
		case "keybinds":
			kb, ok := parseKeybindLine(k, v, source, editable)
			if ok {
				keybinds = append(keybinds, kb)
			}
		case "[[workspace]]":
			if curWS == nil {
				continue
			}
			switch k {
			case "name":
				curWS.Name = unquoteTOML(v)
			case "output", "home_output":
				curWS.Output = unquoteTOML(v)
			case "layout.mode":
				curWS.LayoutMode = unquoteTOML(v)
			case "layout.gap":
				if n, err := strconv.Atoi(stripComment(v)); err == nil {
					curWS.LayoutGap = &n
				}
			case "persistent":
				curWS.Persistent = stripComment(v) == "true"
			}
		case "[[layer_rule]]":
			if curLayer == nil {
				continue
			}
			switch k {
			case "match.namespace":
				curLayer.Namespace = unquoteTOML(v)
			case "match.layer":
				curLayer.Layer = unquoteTOML(v)
			case "blur":
				curLayer.Blur = stripComment(v) == "true"
			case "blur_popups":
				curLayer.BlurPopups = stripComment(v) == "true"
			case "blur_optimized":
				b := stripComment(v) == "true"
				curLayer.BlurOptimized = &b
			case "blur_ignore_alpha":
				if fv, err := strconv.ParseFloat(stripComment(v), 64); err == nil {
					curLayer.BlurIgnoreAlpha = &fv
				}
			case "block_capture":
				curLayer.BlockCapture = stripComment(v) == "true"
			case "dim_behind":
				curLayer.DimBehind = stripComment(v) == "true"
			}
		}
	}
	flush()
	if err := scanner.Err(); err != nil {
		return nil, nil, nil, err
	}
	return keybinds, workspaces, layers, nil
}

func parseKeybindLine(rawKey, rawVal, source string, editable bool) (KeybindRule, bool) {
	chord := unquoteTOML(rawKey)
	if chord == "" {
		return KeybindRule{}, false
	}
	kb := KeybindRule{Chord: chord, Source: source, Editable: editable}
	val := stripComment(rawVal)
	if strings.HasPrefix(val, "{") && strings.HasSuffix(val, "}") {
		inner := strings.TrimSpace(val[1 : len(val)-1])
		for _, pair := range splitInlineTable(inner) {
			peq := strings.IndexByte(pair, '=')
			if peq <= 0 {
				continue
			}
			pk := strings.TrimSpace(pair[:peq])
			pv := strings.TrimSpace(pair[peq+1:])
			switch pk {
			case "action":
				kb.Action = unquoteTOML(pv)
			case "repeat":
				b := pv == "true"
				kb.Repeat = &b
			case "allow_when_locked":
				kb.AllowWhenLocked = pv == "true"
			case "release":
				kb.Release = pv == "true"
			case "submap":
				kb.Submap = unquoteTOML(pv)
			}
		}
	} else {
		kb.Action = unquoteTOML(val)
	}
	return kb, kb.Action != ""
}

func splitInlineTable(s string) []string {
	var parts []string
	var cur strings.Builder
	inQuote := byte(0)
	escaped := false
	for i := 0; i < len(s); i++ {
		c := s[i]
		if inQuote != 0 {
			cur.WriteByte(c)
			if inQuote == '"' && c == '\\' && !escaped {
				escaped = true
				continue
			}
			if c == inQuote && !escaped {
				inQuote = 0
			}
			escaped = false
			continue
		}
		if c == '"' || c == '\'' {
			inQuote = c
			cur.WriteByte(c)
			continue
		}
		if c == ',' {
			parts = append(parts, strings.TrimSpace(cur.String()))
			cur.Reset()
			continue
		}
		cur.WriteByte(c)
	}
	if tail := strings.TrimSpace(cur.String()); tail != "" {
		parts = append(parts, tail)
	}
	return parts
}

func stripComment(s string) string {
	inQuote := byte(0)
	escaped := false
	for i := 0; i < len(s); i++ {
		c := s[i]
		if inQuote != 0 {
			if inQuote == '"' && c == '\\' && !escaped {
				escaped = true
				continue
			}
			if c == inQuote && !escaped {
				inQuote = 0
			}
			escaped = false
			continue
		}
		if c == '"' || c == '\'' {
			inQuote = c
			continue
		}
		if c == '#' {
			return strings.TrimSpace(s[:i])
		}
	}
	return strings.TrimSpace(s)
}

func unquoteTOML(raw string) string {
	s := stripComment(raw)
	if len(s) >= 2 && s[0] == '"' && s[len(s)-1] == '"' {
		if u, err := strconv.Unquote(s); err == nil {
			return u
		}
		return s[1 : len(s)-1]
	}
	if len(s) >= 2 && s[0] == '\'' && s[len(s)-1] == '\'' {
		return s[1 : len(s)-1]
	}
	return s
}

func ListRules() (*RulesSnapshot, error) {
	cfgPath, err := MainConfigPath()
	if err != nil {
		return nil, err
	}
	rulesPath, err := ManagedRulesPath()
	if err != nil {
		return nil, err
	}

	kbMain, wsMain, lrMain, err := parseFile(cfgPath, "config.toml", false)
	if err != nil {
		return nil, err
	}
	kbDMS, wsDMS, lrDMS, err := parseFile(rulesPath, "dms/rules.toml", true)
	if err != nil {
		return nil, err
	}

	// Merge keybinds so managed overrides take precedence over config.toml for the same chord.
	byChord := map[string]KeybindRule{}
	var order []string
	for _, kb := range kbMain {
		if _, exists := byChord[kb.Chord]; !exists {
			order = append(order, kb.Chord)
		}
		byChord[kb.Chord] = kb
	}
	for _, kb := range kbDMS {
		if _, exists := byChord[kb.Chord]; !exists {
			order = append(order, kb.Chord)
		}
		byChord[kb.Chord] = kb
	}
	mergedKB := make([]KeybindRule, 0, len(order))
	for _, c := range order {
		mergedKB = append(mergedKB, byChord[c])
	}

	allWS := append(wsDMS, wsMain...)
	allLR := append(lrDMS, lrMain...)

	if mergedKB == nil {
		mergedKB = []KeybindRule{}
	}
	if allWS == nil {
		allWS = []WorkspaceRule{}
	}
	if allLR == nil {
		allLR = []LayerRule{}
	}

	return &RulesSnapshot{
		Keybinds:   mergedKB,
		Workspaces: allWS,
		Layers:     allLR,
		ConfigPath: cfgPath,
		RulesPath:  rulesPath,
	}, nil
}

func writeManagedRules(keybinds []KeybindRule, workspaces []WorkspaceRule, layers []LayerRule) error {
	rulesPath, err := ManagedRulesPath()
	if err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Dir(rulesPath), 0o755); err != nil {
		return err
	}
	if err := EnsureRulesInclude(); err != nil {
		return err
	}

	oldBytes, hadOld := []byte(nil), false
	if b, err := os.ReadFile(rulesPath); err == nil {
		oldBytes, hadOld = b, true
	}

	var b strings.Builder
	b.WriteString("# Managed by DumbShell Settings UI. Included from ~/.config/umbriel/config.toml.\n")

	if len(keybinds) > 0 {
		sort.Slice(keybinds, func(i, j int) bool { return keybinds[i].Chord < keybinds[j].Chord })
		b.WriteString("\n[keybinds]\n")
		for _, kb := range keybinds {
			if kb.Repeat == nil && !kb.AllowWhenLocked && !kb.Release && kb.Submap == "" {
				fmt.Fprintf(&b, "%s = %s\n", strconv.Quote(kb.Chord), strconv.Quote(kb.Action))
				continue
			}
			fields := []string{fmt.Sprintf("action = %s", strconv.Quote(kb.Action))}
			if kb.Repeat != nil {
				fields = append(fields, fmt.Sprintf("repeat = %t", *kb.Repeat))
			}
			if kb.AllowWhenLocked {
				fields = append(fields, "allow_when_locked = true")
			}
			if kb.Release {
				fields = append(fields, "release = true")
			}
			if kb.Submap != "" {
				fields = append(fields, fmt.Sprintf("submap = %s", strconv.Quote(kb.Submap)))
			}
			fmt.Fprintf(&b, "%s = { %s }\n", strconv.Quote(kb.Chord), strings.Join(fields, ", "))
		}
	}

	for _, ws := range workspaces {
		b.WriteString("\n[[workspace]]\n")
		if ws.Name != "" {
			fmt.Fprintf(&b, "name = %s\n", strconv.Quote(ws.Name))
		}
		if ws.Output != "" {
			fmt.Fprintf(&b, "output = %s\n", strconv.Quote(ws.Output))
		}
		if ws.LayoutMode != "" {
			fmt.Fprintf(&b, "layout.mode = %s\n", strconv.Quote(ws.LayoutMode))
		}
		if ws.LayoutGap != nil {
			fmt.Fprintf(&b, "layout.gap = %d\n", *ws.LayoutGap)
		}
		if ws.Persistent {
			b.WriteString("persistent = true\n")
		}
	}

	for _, lr := range layers {
		b.WriteString("\n[[layer_rule]]\n")
		if lr.Namespace != "" {
			fmt.Fprintf(&b, "match.namespace = %s\n", strconv.Quote(lr.Namespace))
		}
		if lr.Layer != "" {
			fmt.Fprintf(&b, "match.layer = %s\n", strconv.Quote(lr.Layer))
		}
		fmt.Fprintf(&b, "blur = %t\n", lr.Blur)
		if lr.BlurPopups {
			b.WriteString("blur_popups = true\n")
		}
		if lr.BlurOptimized != nil {
			fmt.Fprintf(&b, "blur_optimized = %t\n", *lr.BlurOptimized)
		}
		if lr.BlurIgnoreAlpha != nil {
			fmt.Fprintf(&b, "blur_ignore_alpha = %.2f\n", *lr.BlurIgnoreAlpha)
		}
		if lr.BlockCapture {
			b.WriteString("block_capture = true\n")
		}
		if lr.DimBehind {
			b.WriteString("dim_behind = true\n")
		}
	}

	if err := os.WriteFile(rulesPath, []byte(b.String()), 0o644); err != nil {
		return err
	}

	if _, err := exec.LookPath("umbriel"); err == nil {
		cfgPath, _ := MainConfigPath()
		if _, statErr := os.Stat(cfgPath); statErr == nil {
			if out, valErr := exec.Command("umbriel", "config", "validate", "-c", cfgPath).CombinedOutput(); valErr != nil {
				// Roll back so we never leave a broken config
				if hadOld {
					_ = os.WriteFile(rulesPath, oldBytes, 0o644)
				} else {
					_ = os.Remove(rulesPath)
				}
				return fmt.Errorf("umbriel config validate failed: %s", strings.TrimSpace(string(out)))
			}
			_ = exec.Command("umbriel", "msg", "config-reload").Run()
		}
	}
	return nil
}

func SetKeybind(rule KeybindRule) error {
	rulesPath, err := ManagedRulesPath()
	if err != nil {
		return err
	}
	kbs, wss, lrs, err := parseFile(rulesPath, "dms/rules.toml", true)
	if err != nil {
		return err
	}
	found := false
	for i := range kbs {
		if kbs[i].Chord == rule.Chord {
			kbs[i] = rule
			found = true
			break
		}
	}
	if !found {
		kbs = append(kbs, rule)
	}
	return writeManagedRules(kbs, wss, lrs)
}

func DeleteKeybind(chord string) error {
	rulesPath, err := ManagedRulesPath()
	if err != nil {
		return err
	}
	kbs, wss, lrs, err := parseFile(rulesPath, "dms/rules.toml", true)
	if err != nil {
		return err
	}
	filtered := kbs[:0]
	for _, kb := range kbs {
		if kb.Chord != chord {
			filtered = append(filtered, kb)
		}
	}
	return writeManagedRules(filtered, wss, lrs)
}

func AddWorkspaceRule(rule WorkspaceRule) error {
	rulesPath, err := ManagedRulesPath()
	if err != nil {
		return err
	}
	kbs, wss, lrs, err := parseFile(rulesPath, "dms/rules.toml", true)
	if err != nil {
		return err
	}
	wss = append(wss, rule)
	return writeManagedRules(kbs, wss, lrs)
}

func DeleteWorkspaceRule(index int) error {
	rulesPath, err := ManagedRulesPath()
	if err != nil {
		return err
	}
	kbs, wss, lrs, err := parseFile(rulesPath, "dms/rules.toml", true)
	if err != nil {
		return err
	}
	if index < 0 || index >= len(wss) {
		return fmt.Errorf("workspace rule index %d out of range", index)
	}
	wss = append(wss[:index], wss[index+1:]...)
	return writeManagedRules(kbs, wss, lrs)
}

func AddLayerRule(rule LayerRule) error {
	rulesPath, err := ManagedRulesPath()
	if err != nil {
		return err
	}
	kbs, wss, lrs, err := parseFile(rulesPath, "dms/rules.toml", true)
	if err != nil {
		return err
	}
	lrs = append(lrs, rule)
	return writeManagedRules(kbs, wss, lrs)
}

func DeleteLayerRule(index int) error {
	rulesPath, err := ManagedRulesPath()
	if err != nil {
		return err
	}
	kbs, wss, lrs, err := parseFile(rulesPath, "dms/rules.toml", true)
	if err != nil {
		return err
	}
	if index < 0 || index >= len(lrs) {
		return fmt.Errorf("layer rule index %d out of range", index)
	}
	lrs = append(lrs[:index], lrs[index+1:]...)
	return writeManagedRules(kbs, wss, lrs)
}
