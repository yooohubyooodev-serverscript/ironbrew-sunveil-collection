-- A small "game" exercising methods, metatables, varargs and string ops
local Entity = {}
Entity.__index = Entity

function Entity.new(name, hp)
	return setmetatable({ name = name, hp = hp, log = {} }, Entity)
end

function Entity:damage(amount)
	self.hp -= amount
	self.log[#self.log + 1] = ("%s took %d damage (%d hp left)"):format(self.name, amount, self.hp)
	if self.hp <= 0 then
		self.log[#self.log + 1] = self.name .. " died!"
	end
end

function Entity:heal(amount)
	self.hp += amount
end

local function battle(...)
	local fighters = { ... }
	local round = 1
	while #fighters > 1 do
		local attacker = fighters[(round - 1) % #fighters + 1]
		local victim = fighters[round % #fighters + 1]
		if attacker ~= victim then
			attacker:damage(3 + round)
		end
		for i = #fighters, 1, -1 do
			if fighters[i].hp <= 0 then
				table.remove(fighters, i)
			end
		end
		round += 1
	end
	return fighters[1]
end

local winner = battle(Entity.new("alice", 20), Entity.new("bob", 18), Entity.new("carol", 22))
print("winner:", winner.name, "hp:", winner.hp)
for _, line in ipairs(winner.log) do
	print("  " .. line)
end
