-- SECONDARY RADIO (kv): a second radio channel on top of the normal one. Hear both, talk on either with its own key.
-- Primary radio talk key: +radiotalk (unchanged). Secondary radio talk key: registered by kv-radio (default CAPS LOCK,
-- rebind in GTA settings > Key Bindings > FiveM > "(kv-radio) Radio: talk on secondary radio").
local radio2Channel = 0
radio2Data = {}
radio2Pressed = false

-- bottom right of the screen: "<channel> Mhz [Secondary]" (see ui/js/app.js)
local function updateUI2(extra)
	local msg = { radio2Channel = radio2Channel }
	if extra ~= nil then msg.usingRadio2 = extra end
	sendUIMessage(msg)
end

RegisterNetEvent('pma-voice:syncRadioData2', function(tbl)
	radio2Data = tbl
	for tgt, enabled in pairs(tbl) do
		if tgt ~= playerServerId then
			toggleVoice(tgt, enabled, 'radio')
		end
	end
end)

RegisterNetEvent('pma-voice:setTalkingOnRadio2', function(plySource, enabled)
	toggleVoice(plySource, enabled, 'radio')
	radio2Data[plySource] = enabled
	playMicClicks(enabled)
end)

RegisterNetEvent('pma-voice:addPlayerToRadio2', function(plySource)
	radio2Data[plySource] = false
	if radio2Pressed then
		playerTargets(radio2Data, MumbleIsPlayerTalking(PlayerId()) and callData or {})
	end
end)

RegisterNetEvent('pma-voice:removePlayerFromRadio2', function(plySource)
	if plySource == playerServerId then
		for tgt, _ in pairs(radio2Data) do
			if tgt ~= playerServerId then
				toggleVoice(tgt, false, 'radio')
			end
		end
		radio2Data = {}
		radio2Channel = 0
		if radio2Pressed then
			radio2Pressed = false
			MumbleClearVoiceTargetPlayers(voiceTarget)
			TriggerEvent('pma-voice:radio2Active', false)
		end
		updateUI2(false)
		playerTargets(MumbleIsPlayerTalking(PlayerId()) and callData or {})
	else
		toggleVoice(plySource, false)
		radio2Data[plySource] = nil
		if radio2Pressed then
			playerTargets(radio2Data, MumbleIsPlayerTalking(PlayerId()) and callData or {})
		end
	end
end)

--- sets the local players secondary radio channel (0 = leave). Does not change their primary radio.
function setRadio2Channel(channel)
	if GetConvarInt('voice_enableRadios', 1) ~= 1 then return end
	type_check({channel, "number"})
	TriggerServerEvent('pma-voice:setPlayerRadio2', channel)
	radio2Channel = channel
	updateUI2()
end
exports('setRadio2Channel', setRadio2Channel)
exports('getRadio2Channel', function() return radio2Channel end)

-- set from the server (export setPlayerRadio2)
RegisterNetEvent('pma-voice:clSetPlayerRadio2', function(channel)
	if GetConvarInt('voice_enableRadios', 1) ~= 1 then return end
	radio2Channel = channel
	updateUI2()
end)

-- returns 'ok' or the reason it did not start (kv-radio shows that to the player)
local function startRadio2Talk()
	if GetConvarInt('voice_enableRadios', 1) ~= 1 then return 'disabled' end
	if isDead() then return 'dead' end
	if radioPressed or radio2Pressed then return 'busy' end          -- one transmission at a time
	if radio2Channel <= 0 then return 'not_connected' end
	playerTargets(radio2Data, MumbleIsPlayerTalking(PlayerId()) and callData or {})
	TriggerServerEvent('pma-voice:setTalkingOnRadio2', true)
	radio2Pressed = true
	playMicClicks(true)
	updateUI2(true)
	Citizen.CreateThread(function()
		TriggerEvent('pma-voice:radio2Active', true)
		while radio2Pressed do
			Wait(0)
			SetControlNormal(0, 249, 1.0)
			SetControlNormal(1, 249, 1.0)
			SetControlNormal(2, 249, 1.0)
		end
	end)
	return 'ok'
end

local function stopRadio2Talk()
	if radio2Pressed then
		radio2Pressed = false
		MumbleClearVoiceTargetPlayers(voiceTarget)
		playerTargets(MumbleIsPlayerTalking(PlayerId()) and callData or {})
		TriggerEvent('pma-voice:radio2Active', false)
		playMicClicks(false)
		TriggerServerEvent('pma-voice:setTalkingOnRadio2', false)
		updateUI2(false)
	end
end

-- The talk key itself is registered by kv-radio ("Radio: talk on secondary radio" in the FiveM key bindings, default Caps Lock),
-- which calls these exports. The commands stay so other resources / the console can use them too.
exports('startRadio2Talk', startRadio2Talk)
exports('stopRadio2Talk', stopRadio2Talk)
RegisterCommand('+radiotalk2', startRadio2Talk, false)
RegisterCommand('-radiotalk2', stopRadio2Talk, false)

-- rejoin the secondary channel after the client (re)initialises, same as the primary radio does
CreateThread(function()
	Wait(3000)
	local ch = tonumber(LocalPlayer.state.radioChannel2)
	if ch and ch ~= 0 then setRadio2Channel(ch) end
end)
