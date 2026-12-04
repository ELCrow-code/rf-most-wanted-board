-- FiveM Project 2026-12-04: police evidence moved from the old bulletin-board spot (459.07, -984.07) to the
-- evidence-room doors in the Mission Row basement (vec4 465.31, -990.07, 24.91, 273.9).
-- The Most Wanted board is a separate spot in the station lobby (442.53, -995.29, 30.69), see resources\[police]\fp_wanted.
-- Stored evidence is kept by locker id (evidence-<id>), not by place, so nothing stored was lost by moving.
return {
	{
		coords = vec3(465.31, -990.07, 24.91),
		target = { -- qtarget support
			name = 'mrpd_evidence', -- name of zone must be uniuqe
			loc = vec3(465.31, -990.07, 24.91),
			length = 2.6,
			width = 2.6,
			heading = 273.9,
			minZ = 22.0,
			maxZ = 25.0
		}
	}
}