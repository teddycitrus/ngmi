--!strict
--------------------------------------------------------------------------------
-- Audio/Player.luau
-- Plays the game's own recorded audio (tools/audio): one-shots packed into
-- sprite sheets, played with Sound.PlaybackRegion, plus single loops and music.
-- Every call is a no-op for a clip whose sheet has no uploaded asset id yet, so
-- callers keep their old sounds as a fallback until the upload lands.
--------------------------------------------------------------------------------

local ContentProvider = game:GetService("ContentProvider")
local SoundService = game:GetService("SoundService")

local Library = require(script.Parent:WaitForChild("Library"))

local AudioPlayer = {}

export type Opts = {
	parent: Instance?, -- a BasePart or Attachment for 3D; nil plays 2D
	volume: number?,
	speed: number?,
	maxDistance: number?, -- 3D rolloff end, studs
	group: SoundGroup?,
}

-- clip id prefix -> clip ids, built on first use
local LOAD_TIMEOUT = 15 -- a sound that has not loaded by then is dropped

local prefixCache: { [string]: { string } } = {}
local rng = Random.new()

--- The asset id a clip or single plays from, or "" before it is uploaded.
function AudioPlayer.assetOf(key: string): string
	local clip = Library.clips[key]
	if clip then
		return Library.sheets[clip.sheet] or ""
	end
	return Library.singles[key] or ""
end

function AudioPlayer.has(key: string): boolean
	return AudioPlayer.assetOf(key) ~= ""
end

--- Point an existing Sound at a clip or single. Returns false (and leaves the
--- Sound untouched) when that audio is not uploaded yet.
function AudioPlayer.apply(sound: Sound, key: string): boolean
	local id = AudioPlayer.assetOf(key)
	if id == "" then
		return false
	end
	sound.SoundId = id
	local clip = Library.clips[key]
	if clip then
		local region = NumberRange.new(clip.from, clip.to)
		sound.PlaybackRegionsEnabled = true
		sound.PlaybackRegion = region
		sound.LoopRegion = region
	else
		sound.PlaybackRegionsEnabled = false
	end
	return true
end

--- Play a clip or single once. Returns the Sound, or nil if it is not uploaded.
function AudioPlayer.play(key: string, opts: Opts?): Sound?
	local o: Opts = opts or {}
	local sound = Instance.new("Sound")
	if not AudioPlayer.apply(sound, key) then
		sound:Destroy()
		return nil
	end
	sound.Name = key
	sound.Volume = o.volume or 1
	sound.PlaybackSpeed = o.speed or 1
	sound.RollOffMode = Enum.RollOffMode.InverseTapered
	sound.RollOffMinDistance = 6
	sound.RollOffMaxDistance = o.maxDistance or 80
	if o.group then
		sound.SoundGroup = o.group
	end
	sound.Parent = o.parent or SoundService
	sound:Play()
	local clip = Library.clips[key]
	-- The clean-up timer starts once the audio has loaded, not now: a sheet
	-- still downloading would otherwise lose the end of its line.
	task.spawn(function()
		AudioPlayer.waitLoaded(sound, LOAD_TIMEOUT)
		local length = if clip then clip.to - clip.from elseif sound.TimeLength > 0 then sound.TimeLength else 30
		task.wait(length / math.max(0.05, sound.PlaybackSpeed) + 0.5)
		if sound.Parent then
			sound:Destroy()
		end
	end)
	return sound
end

--- Yield until a sound's audio has loaded (so it is really playing), at most
--- `timeout` seconds. Returns whether it loaded.
function AudioPlayer.waitLoaded(sound: Sound, timeout: number): boolean
	if sound.IsLoaded then
		return true
	end
	local by = os.clock() + timeout
	while not sound.IsLoaded and sound.Parent ~= nil and os.clock() < by do
		task.wait()
	end
	return sound.IsLoaded
end

--- Every clip id that starts with a prefix ("sfx_step_tile_" -> its takes).
function AudioPlayer.clipsWith(prefix: string): { string }
	local list = prefixCache[prefix]
	if not list then
		local found = {}
		for id in Library.clips do
			if string.sub(id, 1, #prefix) == prefix then
				table.insert(found, id)
			end
		end
		table.sort(found)
		prefixCache[prefix] = found
		list = found
	end
	return list
end

--- Play a random take among the clips that start with a prefix.
function AudioPlayer.playAny(prefix: string, opts: Opts?): Sound?
	local list = AudioPlayer.clipsWith(prefix)
	if #list == 0 then
		return nil
	end
	return AudioPlayer.play(list[rng:NextInteger(1, #list)], opts)
end

--- The voiced line for a caption, if one was recorded. `speaker` picks the
--- voice (lowercase cast name: sarah, max, ngmi, ...); nil takes any recording.
function AudioPlayer.voiceClip(caption: string, speaker: string?): string?
	local bySpeaker = Library.voice[caption]
	if not bySpeaker then
		return nil
	end
	local takes = if speaker then bySpeaker[string.lower(speaker)] else nil
	if not takes then
		for _, t in bySpeaker do
			takes = t
			break
		end
	end
	if not takes or #takes == 0 then
		return nil
	end
	return takes[rng:NextInteger(1, #takes)]
end

--- Speak a caption's recorded line. Returns the Sound, or nil if none exists.
function AudioPlayer.voice(caption: string, speaker: string?, opts: Opts?): Sound?
	local clip = AudioPlayer.voiceClip(caption, speaker)
	return if clip then AudioPlayer.play(clip, opts) else nil
end

--- A random line from a voice group (ngmi_mutter, ngmi_chase, ...), optionally
--- only from one speaker.
function AudioPlayer.voiceFromGroup(group: string, speaker: string?, opts: Opts?): Sound?
	local ids = Library.voiceGroups[group]
	if not ids then
		return nil
	end
	local pool = ids
	if speaker then
		pool = {}
		local tag = "vo_" .. string.lower(speaker) .. "_"
		for _, id in ids do
			if string.sub(id, 1, #tag) == tag then
				table.insert(pool, id)
			end
		end
	end
	if #pool == 0 then
		return nil
	end
	return AudioPlayer.play(pool[rng:NextInteger(1, #pool)], opts)
end

--- Load every uploaded sheet and single in the background so the first play of
--- each has no gap. Call once on the client.
function AudioPlayer.preload()
	task.spawn(function()
		local items: { Instance } = {}
		local function add(id: string)
			if id ~= "" then
				local s = Instance.new("Sound")
				s.SoundId = id
				table.insert(items, s)
			end
		end
		for _, id in Library.sheets do
			add(id)
		end
		for _, id in Library.singles do
			add(id)
		end
		pcall(function()
			ContentProvider:PreloadAsync(items)
		end)
		for _, s in items do
			s:Destroy()
		end
	end)
end

return AudioPlayer
