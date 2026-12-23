local CodeQuality = require("@lpm/code-quality@v0.11.0")
local FlipbookBatteries = require("@flipbook-batteries")

local run = FlipbookBatteries.run

local sources = {
	"src",
	"cli.luau",
	".lute",
	"project.luau",
	"pkg.luau",
}

run("stylua", { "--check", "." })
CodeQuality.lint(sources)
run("lute", { "check", table.unpack(sources) })
