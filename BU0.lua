local urls = {
	"https://raw.githubusercontent.com/pre1018-oss/Previewer/refs/heads/main/AU.lua",
	"https://raw.githubusercontent.com/pre1018-oss/Previewer/refs/heads/main/BU.lua",
}

for i, url in ipairs(urls) do
	local ok, src = pcall(function()
		return game:HttpGet(url)
	end)
	if not ok or type(src) ~= "string" or #src == 0 then
		warn(string.format("[Loader %d] Fetch failed: %s", i, tostring(src)))
		return
	end

	local fn, compileErr = loadstring(src)
	if not fn then
		warn(string.format("[Loader %d] Compile failed: %s", i, tostring(compileErr)))
		return
	end

	local ran, runErr = pcall(fn)
	if not ran then
		warn(string.format("[Loader %d] Runtime failed: %s", i, tostring(runErr)))
		return
	end
end
