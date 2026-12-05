-- Recursive Fibonacci with closures and multret returns
local function fib(n)
	if n < 2 then
		return n
	end
	return fib(n - 1) + fib(n - 2)
end

local function take2(a, b, ...)
	return a, b, ...
end

print(fib(15))
print(take2(1, 2, 3, 4, 5))
