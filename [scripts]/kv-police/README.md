# kv-police

1. Drop `kv-police` into resources and add to server.cfg:

       ensure kv-core
       ensure kv-notify
       ensure kv-police
       add_ace group.admin kvpolice.admin allow

2. Officers are anyone with the kv-core `police` job; grades 0-4 are Recruit, Officer, Sergeant, Lieutenant, Chief. Certifications (ARV, TSG, CID, K9, bike...) are awarded in the MDT (kv-mdt). Firearms and certified vehicles only show to officers who hold the matching cert. The old /pdadmin unit setting still counts as that cert.
3. Keys: G cuff, H escort, J put in or take out of vehicle. E at any duty point, armoury, scanner or garage.
4. `/pdadmin` adds, moves and deletes locations and manages officers.
5. Press E at a duty point to sign on. F9 is the panic button.

More: `/pdsearch` searches a cuffed person and seizes armoury weapons.
Going off duty returns your kit.
Custody: fingerprint a cuffed suspect, set minutes, then Book into custody. Time left survives a rejoin.
Add your cells and release point in /pdadmin first.

Needs OneSync, kv-core and kv-notify. Weapons are given natively; change Bridge.GiveWeapon for item-based inventories.

Radial menu (kv-radial): Police shows while on duty, PD Admin shows for admins. Start kv-radial as usual; no edits to it are needed.

Blips: `/pdblips` (or PD Admin > Blips) creates map blips where you stand, with name, icon, colour, size and who sees them.

MDT: with kv-mdt running, officers can jail a cuffed suspect straight from an incident (`exports['kv-police']:Jail(officer, target, minutes, reason)`). Time is capped at `Config.MaxMinutes`.

## Evidence lockers
In `/pdadmin` > Locations, add an "Evidence lockers" point where you stand (or radial PD Admin > Add here > Evidence). On-duty officers get an "Open the evidence lockers" press E prompt there. A small box asks for a locker number, then that numbered stash opens. The same number opens the same stash from any evidence point. Limits (locker count, minimum rank, slots, weight) are in `Config.Evidence`. kv-inventory is supported out of the box: the locker opens as the side panel next to your inventory (drag items in and out, Ctrl+click quick moves) and its contents are saved by kv-police. ox_inventory and qb-inventory are detected too; for any other inventory set `Config.Evidence.open`.

## Incident stashes (kv-mdt)
`exports['kv-police']:OpenStash(src, id, title)` opens a stash by id for a player (server side only, so the calling resource does the permission check). kv-mdt uses it for the per-incident stash button. Contents are saved by kv-police and the stash closes for moves if the player walks more than 15 m away.
