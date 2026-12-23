local process = require("@std/process")

local result = process.run({
	"lute",
	"pkg",
	"install",
	"--vendor",
}, { stdio = "inherit" })
assert(result.ok, `lute pkg install failed ({result.exitcode})`)
