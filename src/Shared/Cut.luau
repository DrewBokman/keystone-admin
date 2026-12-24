--!strict
--- The beginning of a text, at most this many bytes long and without half a character at its end.
return function(text: string, length: number): string
	if #text <= length then
		return text
	end
	while length > 0 and string.find(text, "^[\128-\191]", length + 1) do
		length -= 1
	end
	return string.sub(text, 1, length)
end
