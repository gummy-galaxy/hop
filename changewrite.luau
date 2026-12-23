return {
	-- Raised from the default of 1 for the Changewrite v0.17.1 migration, which
	-- converts five pending Markdown entries to Luau alongside its own entry.
	-- Remove once those entries are merged and released.
	maxEntriesPerPullRequest = 6,
	version = {
		current = "0.1.0",
		mirror = {
			{ file = "pkg.luau" },
		},
	},
}
