# Living Brain Fix

The previous build detected job NPCs but did not actually register their job schedule.
This build calls the Jobs system when an occupation is detected, so shopkeepers,
mechanics, etc. receive a workplace, home and daily schedule immediately.

Job NPCs can now take control from ambient GTA/other idle animation tasks when a
brain decision is executed.


## v2.1 startup fix
- Fixed `requestSync` crashing when the spatial NPC grid had not finished initializing.
- Fixed manager/grid initialization ordering so early client sync requests are safe.

## Ambient population integration hardening
- Kept the existing-ped-only design: the population manager discovers nearby GTA ambient pedestrians and does not call `CreatePed`.
- Filters out player peds, non-human/dead peds, and (by default) mission/script-owned peds to reduce interference with missions and other resources.
- For networked peds, only the current network owner client may register the entity.
- Fixed a pending-registration deduplication bug: a ped awaiting server acknowledgement is now treated as registered-in-progress, preventing repeated registration requests.
- Correlates server acknowledgements by the exact NPC request ID instead of matching the nearest ped by coordinates.
- Adds a timeout so a rejected/lost registration can be retried, and adds a server-side idempotency guard for duplicate request IDs.
