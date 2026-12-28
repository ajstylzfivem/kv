# kv-mdt

server.cfg, in this order:

    ensure oxmysql
    ensure kv-core
    ensure kv-notify
    ensure kv-radial
    ensure kv-mdt
    ensure kv-police
    add_ace group.admin kvmdt.admin allow

Open with F6, /mdt or the radial menu while on duty. All database tables create themselves.
Management pages show for job grades with isboss in jobs.lua, and for kvmdt.admin.

## What it does

- **Dashboard**: open incidents / warrants / BOLOs, wanted list, recent incidents, who is on duty, your certifications, notices.
- **Person search**: search by name (first and last together), citizen ID or phone number. Wanted people are flagged.
- **Person profile**: citizen ID, DOB, phone, gender, nationality, job, photo, markers (Armed, Violent...), notes, warrants,
  recent charges, incidents they were in, and their vehicles. Buttons to start an incident or issue a warrant.
- **Incidents**: add suspects, officers, civilians, witnesses and victims (search anyone, or pick an officer on duty).
  Suspects get charges from the penal code. When the suspect is next to you, **Jail** sends them to a cell for the
  total of their charges and takes the fine. **Fine only** sentences without jail. Every action is written to the incident's updates.
- **Logo**: put a PNG in `html/logos/` and set `logo = 'police.png'` on the department in `config.lua` to show it instead of the title text.
- **Dispatch**: live map with a blue dot for every on duty officer in your department, updating every few seconds. Every active kv-dispatch call also shows as a flashing circle (blue for police, green for ambulance) with its title and the caller's gender; it stops flashing once someone is responding, and clicking it highlights the call in the list. Scroll to zoom,
  drag to pan, click a unit in the list to jump to them. Put your map image in `html/map/` and set `Config.Dispatch.map`
  (or use a https:// link). If dots sit in the wrong place, an admin (ACE `kvmdt.admin`) can stand somewhere recognisable, open Dispatch, press **Calibrate** and click where they are on the map (do it at 4 spots spread around the map, one north, one south, one east and one west, and it fits the position and scale to all of them; saved for everyone, **Reset calibration** undoes it). You can also adjust `Config.Dispatch.bounds`. With no image you get a plain grid.
- **Fade**: the MDT fades out when the mouse is off it so you can see the game behind, and comes back when you move the mouse over it.
- **Callsigns**: every officer sets their own callsign with the box at the top right of the Dashboard. It replaces their name on the Dispatch map and is shown next to them on the dashboard and dispatch lists.
- **Vehicle search**: lists every registered vehicle (from `Config.VehiclesTable`) like incidents. Search by plate, model, owner name or
  citizen ID. Click one to open the owner's profile; a red badge shows if the owner has an open warrant.
- **Penal code**: every officer can see it, management add, edit and delete charges (fine + jail minutes, 0 = fine only).
- **Warrants / BOLOs / templates / notices** as before. Warrants now pick a person from a search and are closed automatically when that person is jailed.
- **Certifications**: 20 starter police certs (Response Driver, Advanced Driver, Pursuit, RPU, Motorcyclist, Taser, ARV, Firearms
  Commander, TSG, Public Order, Negotiator, K9, CID, SIO, Forensics, Custody, Air Support, First Aid, Dispatcher, Tutor).
  Bosses award them per officer (including officers who are offline) and can add more. Certifications are never given automatically by rank.
  New certs you add to `Config.Certs` appear after a restart, unless a boss deleted them.

## Bodycams

- `/bodycam` (or the radial menu) switches your camera on or off while on duty. A recording panel shows top right.
- A boss gives viewing access under **Certifications** with **View live bodycams**. Holders get a **Bodycams** page listing
  active cameras in their own department. Arrow keys switch camera, Backspace stops.
- While watching, your character is hidden below the officer being watched so the game streams their area in, then put back.
  Anticheat or anti-teleport scripts may need to allow this.

## Working with kv-police

kv-police now reads certifications from the MDT:

- `arv` unlocks firearms in the armoury and the ARV car, `tsg` the TSG carrier, `cid` the unmarked CID car,
  `bike` the motorbike, `k9` the dog unit. Edit `Config.Items` / `Config.Vehicles` in kv-police to change which cert unlocks what.
- Jailing from the MDT uses `exports['kv-police']:Jail(...)`. Time is capped by kv-police `Config.MaxMinutes` (60). Raise it
  there and in `Config.Jail.MaxMinutes` here if you want longer sentences.
- Fines are taken with `RemoveMoney` from `Config.Jail.Account`. Turn off with `CollectFines = false`.

Exports for your other scripts:

    exports['kv-mdt']:HasCert(source, 'arv')   -- true / false
    exports['kv-mdt']:GetCerts(source)         -- { 'arv', 'taser' }
    exports['kv-mdt']:IsWanted('ABC12345')     -- true if they have an open warrant

Incidents written with the old MDT are moved across automatically the first time this version starts.

## Incident stash
On an open incident, the little page icon next to the title opens that incident's own stash. The first click gives the incident a random stash id (saved in a new `stash` column, added automatically); every click after that opens the same stash. Needs kv-police and kv-inventory running. Anyone who can open the incident (rank/certification lock included) can open its stash. Deleting an incident does not empty its stash.
