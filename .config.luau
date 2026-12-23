return {
	luau = {
		languagemode = "strict",
		aliases = {
			lint = "~/.lute/typedefs/1.0.1/lint",
			lute = "~/.lute/typedefs/1.0.1/lute",
			std = "~/.lute/typedefs/1.0.1/std",
			lpm = "./.lpm",
			root = "./src",
			repo = ".",
			batteries = "./.lpm/batteries@v1.0.1-nightly.20261219",
			["flipbook-batteries"] = "./.lpm/flipbook-batteries@v0.14.0",
		},
	},
	lute = {
		lint = {
			ruleconfigs = {
				if_same_then_else = { off = false },
			},
		},
	},
}
