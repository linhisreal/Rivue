-- Copyright (c) 2025-2026 linhisreal (ThisisLinh)
-- Licensed under the Rivue License, based on PolyForm Noncommercial 1.0.0. See LICENSE.

--[[
	builds everything you'd ship into build/

	lune run build              RivueUI.rbxm, RivueRemote.rbxm, RivueRouter.rbxm, RivueDevTools.rbxm and the dev place
	lune run build minify       also RivueUI.min.rbxm: comments and whitespace stripped by darklua
]]

local fs = require("@lune/fs")
local process = require("@lune/process")

local OUT = "build"

local function exec(program: string, args: { string })
	print(`> {program} {table.concat(args, " ")}`)
	local result = process.exec(program, args, { stdio = "inherit" })
	if not result.ok then
		print(`{program} failed with exit code {result.code}`)
		process.exit(1)
	end
end

if fs.isDir(OUT) then
	fs.removeDir(OUT)
end
fs.writeDir(OUT)

exec("rojo", { "build", "packages/rivue-ui", "-o", `{OUT}/RivueUI.rbxm` })
exec("rojo", { "build", "packages/rivue-remote", "-o", `{OUT}/RivueRemote.rbxm` })
exec("rojo", { "build", "packages/rivue-router", "-o", `{OUT}/RivueRouter.rbxm` })
exec("rojo", { "build", "packages/rivue-devtools", "-o", `{OUT}/RivueDevTools.rbxm` })
exec("rojo", { "build", "default.project.json", "-o", `{OUT}/RivueDevPlace.rbxl` })

if table.find(process.args, "minify") then
	local dir = `{OUT}/minified`
	exec("darklua", { "process", "packages/rivue-ui/src", `{dir}/src`, "--config", ".darklua.json" })
	fs.writeFile(
		`{dir}/default.project.json`,
		[[{ "name": "RivueUI", "tree": { "$path": "src", "LICENSE": { "$path": "../../packages/rivue-ui/LICENSE.txt" } } }]]
	)
	exec("rojo", { "build", dir, "-o", `{OUT}/RivueUI.min.rbxm` })
end

print(`Built into {OUT}/`)
