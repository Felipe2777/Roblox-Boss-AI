--[[
	-----------------------------------------------------------------------
	NOMBRE: 	Advanced Boss AI (Certification Edition) v8 - FINAL PERFECT
	AUTOR:  	[Tu Nombre]
	
	CORRECCIONES DEFINITIVAS:
	1. FIXED JITTER/TELEPORT: Se reactivó 'AutoRotate = true' durante la persecución.
	   La rotación manual (CFrame Lerp) causaba conflictos físicos al moverse.
	2. FIXED STOPPING: Se eliminó la tolerancia de distancia que congelaba al NPC.
	3. NETWORK OWNERSHIP: Se fuerza la propiedad de red al servidor para evitar lag visual.
	4. THREADING: Uso de task.spawn para cálculos pesados sin frenar el movimiento.
	-----------------------------------------------------------------------
]]

-- === 1. SERVICIOS ===
local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")
local Workspace = game:GetService("Workspace")

-- === 2. DECLARACIÓN ANTICIPADA ===
local attackMelee, attackRanged, moveSmart, updateAI 

-- === 3. REFERENCIAS ===
local npc = script.Parent
local humanoid = npc:WaitForChild("Humanoid")
local rootPart = npc:WaitForChild("HumanoidRootPart")

-- CONFIGURACIÓN DE RED (CRUCIAL PARA EVITAR TELETRANSPORTES)
-- Esto obliga al servidor a calcular la posición, evitando que el cliente del jugador
-- intente "adivinar" dónde está el zombie y lo teletransporte.
if rootPart:CanSetNetworkOwnership() then
	rootPart:SetNetworkOwner(nil)
end

humanoid.AutoRotate = true -- ¡ACTIVADO! (Arregla el jitter al caminar)

-- === 4. CONFIGURACIÓN ===
local SETTINGS = {
	DetectionRange = 300,
	AttackRangeMelee = 8,       
	AttackRangeRanged = 65,     
	DamageMelee = 25,
	DamageSpecial = 45,

	CooldownAttack = 1.5,
	CooldownSpecial = 8,

	WalkSpeed = 16,
	RunSpeed = 24,

	-- Frecuencia de actualización de ruta (segundos)
	PathUpdateRate = 0.2
}

-- === 5. ESTADO ===
local currentTarget = nil

-- Timers
local lastAttackTime = 0
local lastSpecialTime = 0
local lastPathTime = 0

-- Flags
local isEnraged = false      
local isBusy = false         -- Bloqueo de acciones (Atacando)
local currentDest = Vector3.new(0,0,0) -- Para evitar spammear MoveTo

-- === 6. FUNCIONES AUXILIARES ===

local function getDistance(pos1, pos2)
	return (pos1 - pos2).Magnitude
end

-- Raycast para ver si hay pared (Vision Check)
local function hasLineOfSight(target)
	if not target then return false end
	local origin = rootPart.Position + Vector3.new(0, 2, 0)
	local dest = target.HumanoidRootPart.Position
	local dir = dest - origin

	local params = RaycastParams.new()
	params.FilterDescendantsInstances = {npc}
	params.FilterType = Enum.RaycastFilterType.Exclude

	local result = Workspace:Raycast(origin, dir, params)
	if result then
		return result.Instance:IsDescendantOf(target)
	end
	return true -- Si es nil, no hay obstáculo
end

-- Raycast frontal para navegación (Obstacle Check)
local function isPathBlocked(targetPos)
	local origin = rootPart.Position + Vector3.new(0, 2, 0)
	local dir = (targetPos - origin).Unit * 8 -- Mirar 8 studs adelante
	local params = RaycastParams.new()
	params.FilterDescendantsInstances = {npc}
	params.FilterType = Enum.RaycastFilterType.Exclude

	local result = Workspace:Raycast(origin, dir, params)
	return result and result.Instance.CanCollide
end

local function findNearestTarget()
	local nearestPlr = nil
	local minDistance = SETTINGS.DetectionRange
	for _, player in pairs(Players:GetPlayers()) do
		local char = player.Character
		if char and char:FindFirstChild("Humanoid") and char.Humanoid.Health > 0 then
			local dist = getDistance(rootPart.Position, char.HumanoidRootPart.Position)
			if dist < minDistance then
				minDistance = dist
				nearestPlr = char
			end
		end
	end
	return nearestPlr
end

-- === 7. COMBATE (ATAQUES) ===

attackMelee = function(target)
	if isBusy then return end
	isBusy = true 
	humanoid.AutoRotate = false -- Desactivar rotación automática para control preciso en ataque

	task.spawn(function()
		-- Girar hacia el objetivo antes de golpear
		local lookPos = Vector3.new(target.HumanoidRootPart.Position.X, rootPart.Position.Y, target.HumanoidRootPart.Position.Z)
		rootPart.CFrame = CFrame.lookAt(rootPart.Position, lookPos)

		print("⚔️ [AI] Golpe Melé")
		humanoid.WalkSpeed = 0 

		-- Efecto Visual
		local slash = Instance.new("Part")
		slash.Size = Vector3.new(6, 1, 6)
		slash.CFrame = rootPart.CFrame * CFrame.new(0, 0, -4) * CFrame.Angles(0,0,math.rad(45))
		slash.Transparency = 0.5; slash.BrickColor = BrickColor.new("Bright red")
		slash.CanCollide = false; slash.Anchored = true; slash.Parent = Workspace
		Debris:AddItem(slash, 0.2)

		wait(0.3) -- Tiempo de impacto

		-- Lógica de Daño (Spatial Query)
		local overlapParams = OverlapParams.new()
		overlapParams.FilterDescendantsInstances = {npc}
		local hitBoxCF = rootPart.CFrame * CFrame.new(0, 0, -3.5)
		local parts = Workspace:GetPartBoundsInBox(hitBoxCF, Vector3.new(5, 6, 5), overlapParams)
		local hitList = {}

		for _, part in pairs(parts) do
			local h = part.Parent:FindFirstChild("Humanoid")
			local hrp = part.Parent:FindFirstChild("HumanoidRootPart")
			if h and h.Health > 0 and not hitList[h] and hrp then
				h:TakeDamage(SETTINGS.DamageMelee)
				hitList[h] = true
				-- Knockback
				local dir = (hrp.Position - rootPart.Position).Unit
				hrp:ApplyImpulse(dir * 1000 + Vector3.new(0, 500, 0))
			end
		end

		wait(0.4) -- Recovery
		humanoid.WalkSpeed = isEnraged and SETTINGS.RunSpeed or SETTINGS.WalkSpeed
		humanoid.AutoRotate = true -- Reactivar rotación para moverse
		isBusy = false 
	end)
end

attackRanged = function(target)
	if isBusy then return end
	isBusy = true 
	humanoid.AutoRotate = false

	task.spawn(function()
		-- Girar hacia objetivo
		local lookPos = Vector3.new(target.HumanoidRootPart.Position.X, rootPart.Position.Y, target.HumanoidRootPart.Position.Z)
		rootPart.CFrame = CFrame.lookAt(rootPart.Position, lookPos)

		print("🔥 [AI] Habilidad Especial")
		humanoid.WalkSpeed = 0

		-- Proyectil
		local rock = Instance.new("Part")
		rock.Shape = Enum.PartType.Ball; rock.Size = Vector3.new(3, 3, 3)
		rock.Material = Enum.Material.CrackedLava; rock.BrickColor = BrickColor.new("Really red")
		rock.Position = rootPart.Position + Vector3.new(0, 5, 0)
		rock.CanCollide = false; rock.Parent = Workspace

		local trail = Instance.new("Trail"); trail.Parent = rock
		trail.Attachment0 = Instance.new("Attachment", rock, CFrame.new(0,0.5,0))
		trail.Attachment1 = Instance.new("Attachment", rock, CFrame.new(0,-0.5,0))
		trail.Lifetime = 0.5

		local dir = (target.HumanoidRootPart.Position - rock.Position).Unit
		local bv = Instance.new("BodyVelocity")
		bv.MaxForce = Vector3.new(1e5, 1e5, 1e5); bv.Velocity = dir * 90
		bv.Parent = rock

		-- Loop de impacto manual
		local t = 0
		while t < 3 and rock.Parent do
			t = t + RunService.Heartbeat:Wait()
			local hits = Workspace:GetPartBoundsInRadius(rock.Position, 4)
			for _, p in pairs(hits) do
				if p.Parent ~= npc and p.Parent:FindFirstChild("Humanoid") then
					p.Parent.Humanoid:TakeDamage(SETTINGS.DamageSpecial)
					local ex = Instance.new("Explosion"); ex.Position = rock.Position
					ex.BlastRadius = 6; ex.BlastPressure = 0; ex.Parent = Workspace
					rock:Destroy()
					break
				end
			end
		end
		if rock.Parent then rock:Destroy() end

		wait(0.5)
		humanoid.WalkSpeed = isEnraged and SETTINGS.RunSpeed or SETTINGS.WalkSpeed
		humanoid.AutoRotate = true
		isBusy = false
	end)
end

-- === 8. NAVEGACIÓN INTELIGENTE ===

moveSmart = function(targetPos)
	-- Control de frecuencia: No spammear MoveTo si la posición no ha cambiado mucho
	-- Esto arregla el "tartamudeo"
	if (targetPos - currentDest).Magnitude < 2 then 
		return -- Si el destino es casi el mismo, no hacer nada (sigue caminando)
	end

	-- Actualizar destino guardado
	currentDest = targetPos

	-- Lógica de navegación
	if not isPathBlocked(targetPos) then
		-- A. Camino Libre (Directo)
		humanoid:MoveTo(targetPos)
	else
		-- B. Camino Bloqueado (Pathfinding)
		if tick() - lastPathTime > SETTINGS.PathUpdateRate then
			lastPathTime = tick()

			task.spawn(function()
				local path = PathfindingService:CreatePath({AgentRadius = 3, AgentCanJump = true})
				local success = pcall(function() path:ComputeAsync(rootPart.Position, targetPos) end)

				if success and path.Status == Enum.PathStatus.Success then
					local wp = path:GetWaypoints()
					if wp and wp[2] then
						humanoid:MoveTo(wp[2].Position)
						if wp[2].Action == Enum.PathWaypointAction.Jump then 
							humanoid.Jump = true 
						end
					end
				else
					humanoid:MoveTo(targetPos) -- Fallback
				end
			end)
		end
	end
end

-- === 9. CEREBRO PRINCIPAL ===

updateAI = function()
	if isBusy then return end -- Si ataca, no piensa

	-- Fase 2 (Furia)
	if humanoid.Health < (humanoid.MaxHealth * 0.5) and not isEnraged then
		isEnraged = true
		print("😡 [AI] FASE 2 ACTIVADA")
		if npc:FindFirstChild("Body Colors") then
			npc["Body Colors"].TorsoColor3 = Color3.new(1,0,0) 
		end
	end

	humanoid.WalkSpeed = isEnraged and SETTINGS.RunSpeed or SETTINGS.WalkSpeed

	-- Buscar Objetivo
	if not currentTarget or currentTarget.Humanoid.Health <= 0 then
		currentTarget = findNearestTarget()
		return
	end

	local dist = getDistance(rootPart.Position, currentTarget.HumanoidRootPart.Position)
	local canSee = hasLineOfSight(currentTarget)

	-- DECISIONES
	if dist <= SETTINGS.AttackRangeMelee then
		-- Rango Melé
		if tick() - lastAttackTime > SETTINGS.CooldownAttack then
			lastAttackTime = tick()
			attackMelee(currentTarget)
		else
			-- Pequeño truco: Mirar al jugador mientras espera el cooldown
			humanoid:MoveTo(rootPart.Position) -- Frenar
			local lookPos = Vector3.new(currentTarget.HumanoidRootPart.Position.X, rootPart.Position.Y, currentTarget.HumanoidRootPart.Position.Z)
			rootPart.CFrame = CFrame.lookAt(rootPart.Position, lookPos)
		end

	elseif dist <= SETTINGS.AttackRangeRanged and canSee and isEnraged then
		-- Rango Habilidad
		if tick() - lastSpecialTime > SETTINGS.CooldownSpecial then
			lastSpecialTime = tick()
			attackRanged(currentTarget)
		else
			moveSmart(currentTarget.HumanoidRootPart.Position)
		end

	else
		-- Persecución
		moveSmart(currentTarget.HumanoidRootPart.Position)
	end
end

-- Bucle Principal
RunService.Heartbeat:Connect(function()
	if humanoid.Health > 0 then
		updateAI()
	end
end)
