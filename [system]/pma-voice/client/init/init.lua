
AddEventHandler('onClientResourceStart', function(resource)
	if resource ~= GetCurrentResourceName() then
		return
	end
	print('Starting script initialization')

	-- Some people modify pma-voice and mess up the resource Kvp, which means that if someone
	-- joins another server that has pma-voice, it will error out, this will catch and fix the kvp.
	local success = pcall(function()
		local micClicksKvp = GetResourceKvpString('pma-voice_enableMicClicks')
		if not micClicksKvp then
			SetResourceKvp('pma-voice_enableMicClicks', tostring(true))
		else
			if micClicksKvp ~= 'true' and micClicksKvp ~= 'false' then
				error('Invalid Kvp, throwing error for automatic cleaning')
			end
			micClicks = micClicksKvp
		end
	end)

	if not success then
		logger.warn('Failed to load resource Kvp, likely was inappropriately modified by another server, resetting the Kvp.')
		SetResourceKvp('pma-voice_enableMicClicks', tostring(true))
		micClicks = 'true'
	end
	sendUIMessage({
		uiEnabled = GetConvarInt("voice_enableUi", 1) == 1,
		voiceModes = json.encode(Cfg.voiceModes),
		voiceMode = mode - 1
	})

	-- Reinitialize channels if they're set.
	-- The server only fills these state bags once the player has joined, so right after the client starts they can
	-- still be nil. nil ~= 0 is true in Lua, which used to call setRadioChannel(nil) and throw the type_check error.
	local radioChannel = tonumber(LocalPlayer.state.radioChannel)
	if radioChannel and radioChannel ~= 0 then
		setRadioChannel(radioChannel)
	end

	local callChannel = tonumber(LocalPlayer.state.callChannel)
	if callChannel and callChannel ~= 0 then
		setCallChannel(callChannel)
	end
	print('Script initialization finished.')
end)
