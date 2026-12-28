-- job and safe zone rules, used by both client and server
function WeaponBlockReason(cfg, job, coords)
    if coords and not (job and Config.SafeZoneJobs[job.name]) then
        for _, zone in ipairs(Config.SafeZones) do
            if #(coords - zone.coords) <= zone.radius then return 'No weapons in ' .. zone.name end
        end
    end

    if not cfg.jobs or #cfg.jobs == 0 then return end
    for _, entry in ipairs(cfg.jobs) do
        local name, grade = entry:match('^([^:]+):?(%d*)$')
        if job and job.name == name and ((job.grade and job.grade.level) or 0) >= (tonumber(grade) or 0)
            and (not Config.RequireDuty or job.onduty) then
            return
        end
    end
    return 'Your job cannot use this weapon'
end
