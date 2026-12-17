package main

import (
	"github.com/spf13/cobra"
)

var rootCmd = &cobra.Command{
	Use:   "dumbshell",
	Short: "DumbShell CLI (DMS fork for Umbriel)",
	Long:  "DumbShell (dms) is a DMS-based desktop shell with first-class Umbriel Wayland compositor support.",
}

func init() {
	rootCmd.PersistentFlags().StringVarP(shellApp.CustomConfigVar(), "config", "c", "", "Path to a UI config dir (containing shell.qml) to use instead of the embedded UI (env: DMS_SHELL_DIR)")
}
