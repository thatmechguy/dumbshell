package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/duxlabs-dev/dux-shell/core/internal/matugen"
	"github.com/spf13/cobra"
)

var noctaliaListJSON bool

var matugenNoctaliaCmd = &cobra.Command{
	Use:   "noctalia",
	Short: "Manage Noctalia official & community Matugen templates",
	Long:  "Sync, list, enable, and disable Noctalia official and community templates for DMS Matugen.",
}

var matugenNoctaliaSyncCmd = &cobra.Command{
	Use:   "sync",
	Short: "Download or update Noctalia official & community templates",
	Run: func(cmd *cobra.Command, args []string) {
		ctx, cancel := context.WithTimeout(context.Background(), 3*time.Minute)
		defer cancel()
		official, community, err := matugen.SyncNoctaliaTemplates(ctx)
		if err != nil {
			log.Fatalf("Failed to sync Noctalia templates: %v", err)
		}
		fmt.Printf("Synced %d official and %d community Noctalia templates.\n", official, community)
	},
}

var matugenNoctaliaListCmd = &cobra.Command{
	Use:   "list",
	Short: "List available Noctalia official & community templates",
	Run: func(cmd *cobra.Command, args []string) {
		items, err := matugen.ListNoctaliaTemplates()
		if err != nil {
			log.Fatalf("Failed to list Noctalia templates: %v", err)
		}
		if noctaliaListJSON {
			enc := json.NewEncoder(os.Stdout)
			if err := enc.Encode(items); err != nil {
				log.Fatalf("Failed to encode JSON: %v", err)
			}
			return
		}
		if len(items) == 0 {
			fmt.Println("No Noctalia templates found. Run 'dumbshell matugen noctalia sync' first.")
			return
		}
		for _, t := range items {
			mark := "[ ]"
			if t.Enabled {
				mark = "[x]"
			}
			fmt.Printf("%s %-28s %-10s %-12s %s\n", mark, t.Key, t.Source, t.Category, t.Name)
		}
	},
}

var matugenNoctaliaEnableCmd = &cobra.Command{
	Use:   "enable <key-or-id>",
	Short: "Enable a Noctalia template for Matugen",
	Args:  cobra.ExactArgs(1),
	Run: func(cmd *cobra.Command, args []string) {
		tmpl, dropFile, err := matugen.EnableNoctaliaTemplate(args[0])
		if err != nil {
			log.Fatalf("Failed to enable Noctalia template: %v", err)
		}
		fmt.Printf("Enabled %s (%s) -> %s\n", tmpl.Name, tmpl.Key, dropFile)
	},
}

var matugenNoctaliaDisableCmd = &cobra.Command{
	Use:   "disable <key-or-id>",
	Short: "Disable a Noctalia template for Matugen",
	Args:  cobra.ExactArgs(1),
	Run: func(cmd *cobra.Command, args []string) {
		tmpl, err := matugen.DisableNoctaliaTemplate(args[0])
		if err != nil {
			log.Fatalf("Failed to disable Noctalia template: %v", err)
		}
		fmt.Printf("Disabled %s (%s)\n", tmpl.Name, tmpl.Key)
	},
}

func init() {
	matugenNoctaliaListCmd.Flags().BoolVar(&noctaliaListJSON, "json", false, "Output template list as JSON")
	matugenNoctaliaCmd.AddCommand(matugenNoctaliaSyncCmd, matugenNoctaliaListCmd, matugenNoctaliaEnableCmd, matugenNoctaliaDisableCmd)
	matugenCmd.AddCommand(matugenNoctaliaCmd)
}
