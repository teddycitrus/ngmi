--!strict
--------------------------------------------------------------------------------
-- Survival/Api.luau
-- ServerStorage.SurvivalManagerAPI, the BindableFunction other server scripts
-- call (scripts cannot require each other): api:Invoke(action, ...).
--
--   "damage", player, amount, sourceId?  -> true   (can down, never kills)
--   "isHiding" | "isDowned" | "isTurned" | "isDead", player -> boolean
--   "getHealth", player -> number (0 while downed)
--   "humanCount" -> players who have not turned
--------------------------------------------------------------------------------

local ServerStorage = game:GetService("ServerStorage")

export type Handlers = {
	damage: (Player, number, string?) -> (),
	isHiding: (Player) -> boolean,
	isDowned: (Player) -> boolean,
	isTurned: (Player) -> boolean,
	getHealth: (Player) -> number,
	humanCount: () -> number,
}

local Api = {}

function Api.create(handlers: Handlers): BindableFunction
	local bindable = Instance.new("BindableFunction")
	bindable.Name = "SurvivalManagerAPI"
	bindable.OnInvoke = function(action: string, ...: any): any
		if action == "humanCount" then
			return handlers.humanCount()
		end
		local player = (...) :: Player
		if typeof(player) ~= "Instance" or not player:IsA("Player") then
			return nil
		end
		if action == "damage" then
			local _, amount, sourceId = ...
			if type(amount) == "number" then
				handlers.damage(player, amount, if type(sourceId) == "string" then sourceId else nil)
			end
			return true
		elseif action == "isHiding" then
			return handlers.isHiding(player)
		elseif action == "isDowned" then
			return handlers.isDowned(player)
		elseif action == "isTurned" then
			return handlers.isTurned(player)
		elseif action == "isDead" then
			-- Nobody dies at night; "dead" to older callers means out of the fight.
			return handlers.isDowned(player) or handlers.isTurned(player)
		elseif action == "getHealth" then
			return handlers.getHealth(player)
		end
		return nil
	end
	bindable.Parent = ServerStorage
	return bindable
end

return Api
