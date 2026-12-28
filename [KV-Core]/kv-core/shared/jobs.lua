KV.Shared.Jobs = {
    unemployed = {
        label = 'Civilian', defaultDuty = true, offDutyPay = false,
        grades = { ['0'] = { name = 'Freelancer', payment = 10 } },
    },
    police = {
        label = 'Law Enforcement', type = 'leo', defaultDuty = true, offDutyPay = false,
        grades = {
            ['0'] = { name = 'Recruit', payment = 50 },
            ['1'] = { name = 'Officer', payment = 75 },
            ['2'] = { name = 'Sergeant', payment = 100 },
            ['3'] = { name = 'Lieutenant', payment = 125 },
            ['4'] = { name = 'Chief', payment = 150, isboss = true },
        },
    },
    ambulance = {
        label = 'EMS', type = 'ems', defaultDuty = true, offDutyPay = false,
        grades = {
            ['0'] = { name = 'Trainee', payment = 50 },
            ['1'] = { name = 'Paramedic', payment = 75 },
            ['2'] = { name = 'Doctor', payment = 100 },
            ['3'] = { name = 'Chief', payment = 125, isboss = true },
        },
    },
    mechanic = {
        label = 'Mechanic', defaultDuty = true, offDutyPay = false,
        grades = {
            ['0'] = { name = 'Apprentice', payment = 40 },
            ['1'] = { name = 'Mechanic', payment = 65 },
            ['2'] = { name = 'Owner', payment = 90, isboss = true },
        },
    },
        redline = {
        label = 'Redline Mechanic', defaultDuty = true, offDutyPay = false,
        grades = {
            ['0'] = { name = 'Redline Apprentice', payment = 40 },
            ['1'] = { name = 'Redline Mechanic', payment = 65 },
            ['3'] = { name = 'Redline Manager', payment = 90, isboss = true },
            ['4'] = { name = 'Redline Owner', payment = 90, isboss = true },
        },
    },
    taxi = {
        label = 'Taxi', defaultDuty = true, offDutyPay = false,
        grades = {
            ['0'] = { name = 'Driver', payment = 40 },
            ['1'] = { name = 'Manager', payment = 70, isboss = true },
        },
    },
}
