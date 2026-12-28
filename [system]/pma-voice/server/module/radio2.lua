-- SECONDARY RADIO (kv): a second radio channel a player can be on at the same time as their normal one.
-- Primary radio = pma-voice's normal radio (talk key unchanged). Secondary radio = this file + client/module/radio2.lua.
-- Players on a secondary channel hear it while still being connected to their primary channel.
radio2Data = {}

--- adds a player to a secondary radio channel
---@param source number the player
---@param channel number the channel
local function addPlayerToRadio2(source, channel)
	if not canJoinChannel(source, channel) then
		-- same check as the primary radio (addChannelCheck), so job channels stay job only
		return TriggerClientEvent('pma-voice:removePlayerFromRadio2', source, source)
	end
	logger.verbose('[radio2] Added %s to secondary radio %s', source, channel)
	radio2Data[channel] = radio2Data[channel] or {}
	for player, _ in pairs(radio2Data[channel]) do
		TriggerClientEvent('pma-voice:addPlayerToRadio2', player, source)
	end
	voiceData[source] = voiceData[source] or defaultTable(source)
	voiceData[source].radio2 = channel
	radio2Data[channel][source] = false
	TriggerClientEvent('pma-voice:syncRadioData2', source, radio2Data[channel])
end

--- removes a player from a secondary radio channel
function removePlayerFromRadio2(source, channel)
	logger.verbose('[radio2] Removed %s from secondary radio %s', source, channel)
	radio2Data[channel] = radio2Data[channel] or {}
	for player, _ in pairs(radio2Data[channel]) do
		TriggerClientEvent('pma-voice:removePlayerFromRadio2', player, source)
	end
	radio2Data[channel][source] = nil
	if next(radio2Data[channel]) == nil then radio2Data[channel] = nil end
	voiceData[source] = voiceData[source] or defaultTable(source)
	voiceData[source].radio2 = 0
end

--- sets the players secondary radio channel (0 = leave). Does not touch their primary radio.
---@param source number the player
---@param _channel number the channel, or 0
function setPlayerRadio2(source, _channel)
	if GetConvarInt('voice_enableRadios', 1) ~= 1 then return end
	voiceData[source] = voiceData[source] or defaultTable(source)
	local isResource = GetInvokingResource()
	local plyVoice = voiceData[source]
	local channel = tonumber(_channel)
	if not channel then
		if isResource then
			error(("'radioChannel' expected 'number', got: %s"):format(type(_channel)))
		else
			return logger.warn("%s sent a invalid secondary radio, expected 'number', got: %s", source, type(_channel))
		end
	end
	if isResource then
		TriggerClientEvent('pma-voice:clSetPlayerRadio2', source, channel)
	end
	local old = plyVoice.radio2 or 0
	Player(source).state.radioChannel2 = channel
	if channel ~= 0 and old == 0 then
		addPlayerToRadio2(source, channel)
	elseif channel == 0 then
		if old ~= 0 then removePlayerFromRadio2(source, old) end
	elseif old ~= channel then
		removePlayerFromRadio2(source, old)
		addPlayerToRadio2(source, channel)
	end
end
exports('setPlayerRadio2', setPlayerRadio2)

RegisterNetEvent('pma-voice:setPlayerRadio2', function(channel)
	setPlayerRadio2(source, channel)
end)

--- syncs the player talking across all members of their secondary channel
function setTalkingOnRadio2(talking)
	if GetConvarInt('voice_enableRadios', 1) ~= 1 then return end
	voiceData[source] = voiceData[source] or defaultTable(source)
	local channel = voiceData[source].radio2 or 0
	local tbl = radio2Data[channel]
	if tbl then
		tbl[source] = talking
		for player, _ in pairs(tbl) do
			if player ~= source then
				TriggerClientEvent('pma-voice:setTalkingOnRadio2', player, source, talking)
			end
		end
	end
end
RegisterNetEvent('pma-voice:setTalkingOnRadio2', setTalkingOnRadio2)

exports('getPlayersInRadioChannel2', function(channel)
	return radio2Data[channel] or {}
end)
