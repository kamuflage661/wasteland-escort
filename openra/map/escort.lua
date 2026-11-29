--[[
	Wasteland Escort for OpenRA Red Alert.
	The player who starts in the west attacks: walk an infantry soldier up to the captive
	in the concrete jail, stay next to her until you take her chain, then lead her to the
	escape car. The other player defends: hold out for 20 minutes or take her back.
	Killing the captive loses the round for whoever fired the shot.
]]

MatchLength = DateTime.Minutes(20)
GrabTicks = DateTime.Seconds(3)
GrabRange = 1536      -- 1.5 cells
FollowRange = 1300    -- the chain: she stays this close to the holder
EscapeRange = 2048    -- 2 cells from the car
Humans = { "e1", "e2", "e4", "spy", "medi" }
CarSpots = { CarSpot1, CarSpot2, CarSpot3, CarSpot4 }
GuardPoints = { Guard1, Guard2, Guard3, Guard4, Guard5 }

Holder = nil
GrabProgress = { }
GameOver = false
Objectives = { }

Distance = function(a, b)
	local d = a.CenterPosition - b.CenterPosition
	return math.sqrt(d.X * d.X + d.Y * d.Y)
end

IsHuman = function(actor)
	for _, t in ipairs(Humans) do
		if actor.Type == t then
			return true
		end
	end
	return false
end

AliveHumans = function(player)
	local list = { }
	for _, t in ipairs(Humans) do
		for _, a in ipairs(player.GetActorsByType(t)) do
			if not a.IsDead then
				list[#list + 1] = a
			end
		end
	end
	return list
end

SquadOf = function(player)
	local list = AliveHumans(player)
	for _, a in ipairs(player.GetActorsByType("dog")) do
		if not a.IsDead then
			list[#list + 1] = a
		end
	end
	return list
end

Say = function(text)
	Media.DisplayMessage(text, "Escort")
end

EndGame = function(winner, reason)
	if GameOver then
		return
	end
	GameOver = true
	Say(reason)
	local loser = winner == Attacker and Defender or Attacker
	if loser ~= nil then
		loser.MarkFailedObjective(Objectives[loser.InternalName])
	end
	if winner ~= nil then
		winner.MarkCompletedObjective(Objectives[winner.InternalName])
	end
end

-- Pick roles: whoever starts closer to the west spawn attacks.
SetupPlayers = function()
	local players = Player.GetPlayers(function(p) return p.InternalName == "Multi0" or p.InternalName == "Multi1" end)
	for _, p in ipairs(players) do
		local dx = p.HomeLocation.X - AttackSpawn.Location.X
		local dy = p.HomeLocation.Y - AttackSpawn.Location.Y
		if dx * dx + dy * dy < 25 then
			Attacker = p
		else
			Defender = p
		end
	end
	if Attacker ~= nil then
		Objectives[Attacker.InternalName] = Attacker.AddPrimaryObjective("Free the captive and get her to the escape car.")
	end
	if Defender ~= nil then
		Objectives[Defender.InternalName] = Defender.AddPrimaryObjective("Keep the captive for 20 minutes.")
	end
end

WorldLoaded = function()
	Neutral = Player.GetPlayer("Neutral")
	SetupPlayers()
	Captive = Actor.Create("captive", true, { Owner = Neutral, Location = CaptiveHome.Location })
	local spot = Utils.Random(CarSpots)
	Car = Actor.Create("escapecar", true, { Owner = Neutral, Location = spot.Location })
	EndTick = DateTime.GameTime + MatchLength

	Trigger.OnKilled(Captive, function(self, killer)
		if killer ~= nil and killer.Owner == Attacker then
			EndGame(Defender, "The attackers killed the captive. The defenders win.")
		elseif killer ~= nil and killer.Owner == Defender then
			EndGame(Attacker, "The defenders killed the captive. The attackers win.")
		else
			EndGame(Defender, "The captive died. The defenders win.")
		end
	end)

	Say("Attackers: stand next to the captive for 3 seconds to take her chain, then lead her to the escape car.")
	Say("Defenders: hold her for 20 minutes. Whoever kills her loses.")
end

-- Taking the chain: a player's soldiers must stay next to her, uncontested, for GrabTicks.
UpdateGrab = function()
	local near = { }
	for _, p in ipairs({ Attacker, Defender }) do
		if p ~= nil then
			for _, a in ipairs(AliveHumans(p)) do
				if Distance(a, Captive) <= GrabRange then
					near[p.InternalName] = a
				end
			end
		end
	end
	local a = Attacker ~= nil and near[Attacker.InternalName] or nil
	local d = Defender ~= nil and near[Defender.InternalName] or nil
	if a ~= nil and d == nil then
		GrabProgress.attacker = (GrabProgress.attacker or 0) + 5
		GrabProgress.defender = 0
		if GrabProgress.attacker >= GrabTicks then
			Holder = a
			GrabProgress.attacker = 0
			Say("The attackers have the captive's chain!")
		end
	elseif d ~= nil and a == nil then
		GrabProgress.defender = (GrabProgress.defender or 0) + 5
		GrabProgress.attacker = 0
		if GrabProgress.defender >= GrabTicks then
			Holder = d
			GrabProgress.defender = 0
			Say("The defenders took the captive back.")
		end
	else
		GrabProgress.attacker = 0
		GrabProgress.defender = 0
	end
end

-- The chain: she follows whoever holds it.
UpdateChain = function()
	if Holder.IsDead then
		Holder = nil
		Captive.Stop()
		Say("The chain holder is down. The captive is loose.")
		return
	end
	if Distance(Holder, Captive) > FollowRange then
		Captive.Stop()
		Captive.Move(Holder.Location, 1)
	end
end

UpdateBots = function()
	for _, p in ipairs({ Attacker, Defender }) do
		if p ~= nil and p.IsBot then
			local squad = SquadOf(p)
			for _, u in ipairs(squad) do
				if p == Attacker then
					if Holder == u then
						u.Stop()
						u.Move(Car.Location, 1)
					elseif Holder ~= nil and Holder.Owner == p then
						u.AttackMove(Holder.Location, 2)
					elseif u.IsIdle or Utils.RandomInteger(0, 4) == 0 then
						u.AttackMove(Captive.Location, 1)
					end
				else
					if Holder ~= nil and Holder.Owner ~= p then
						u.AttackMove(Holder.Location, 1)
					elseif Holder == u then
						u.Stop()
						u.Move(CaptiveHome.Location, 1)
					elseif u.IsIdle then
						u.AttackMove(Utils.Random(GuardPoints).Location, 2)
					end
				end
			end
		end
	end
end

Tick = function()
	if GameOver or Captive == nil or Captive.IsDead then
		return
	end
	local now = DateTime.GameTime
	if now % 5 ~= 0 then
		return
	end

	if Holder == nil then
		UpdateGrab()
	else
		UpdateChain()
	end

	local left = EndTick - now
	local status = "Time left: " .. Utils.FormatTime(left)
	if Holder ~= nil then
		status = status .. (Holder.Owner == Attacker and "    Attackers hold the chain" or "    Defenders hold the chain")
	end
	UserInterface.SetMissionText(status)

	if Holder ~= nil and Holder.Owner == Attacker and Distance(Holder, Car) <= EscapeRange then
		EndGame(Attacker, "The captive escaped by car. The attackers win!")
	elseif left <= 0 then
		EndGame(Defender, "Time is up. The defenders win!")
	elseif Attacker ~= nil and #AliveHumans(Attacker) == 0 then
		EndGame(Defender, "All attackers are dead. The defenders win!")
	elseif Defender ~= nil and #AliveHumans(Defender) == 0 then
		EndGame(Attacker, "All defenders are dead. The attackers win!")
	end

	if now % 50 == 0 then
		UpdateBots()
	end
end
