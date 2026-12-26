local actionhandlers = {};

-- Perf: constant sets hoisted out of the hot path (T{...}:contains built a new table,
-- metatable and closure per call, then did a linear pairs() scan).
local function Set(list)
    local t = {};
    for _, v in ipairs(list) do t[v] = true; end
    return t;
end

local S_CRIT_MSG        = Set{1, 67};
local S_KICK_EFFECT     = Set{0, 1, 2, 3};
local S_MB_MSG          = Set{252,265,268,269,271,272,274,275,379,650,747};
local S_MISS_WSJA       = Set{158,188,245,324,592,658};
local S_NO_EFFECT       = Set{75,114,156,189,248,283,312,323,336,355,408,422,423,425,659};
local S_TOO_FAR         = Set{78,198,328};
local S_COUNTER         = Set{33,606};
local S_SIMP_EXCLUDE    = Set{23,64,133,204,210,211,212,213,214,350,442,516,531,557,565,582};
local S_SIMP_STATUS     = Set{93,273,522,653,654,655,656,85,284,75,114,156,189,248,283,312,323,336,351,355,408,422,423,425,453,659,158,245,324,658};
local S_SIMP_ABILITY    = Set{129,152,161,162,163,165,229,384,453,603,652,798};
local S_DESPOIL_STEAL   = Set{125,593,594,595,596,597,598,599};
local S_ACTOR_TARGET    = Set{129,152,153,160,161,162,163,164,165,166,167,168,229,244,652};
local S_DESPOIL         = Set{593,594,595,596,597,598,599};
local S_CAT_789         = Set{7, 8, 9};
local S_CAT_PARAM       = Set{3, 4, 5, 6, 11, 13, 14, 15};
local S_CAT_48          = Set{4, 8};
local S_CAT_61415       = Set{6, 14, 15};
local S_CAT_713         = Set{7, 13};
local S_CAT_3711        = Set{3, 7, 11};
local S_CAT_59          = Set{5, 9};
local S_CAT_PREFIX      = Set{1,3,4,6,11,13,14,15};
local S_CAT_CRITWS      = Set{1,3,11};
local S_CAT_PARRY       = Set{3,4,6,11,13,14,15};

-- Perf: literal lists (old gsub chain order) for gFuncs.Subst.
local SUB_VALS = {}
local LITS_MAIN = gFuncs.Lits{'${spell}','${ability}','${item}','${item2}','${weapon_skill}','${abil}','${numb}',"${actor}'s",'${actor}',"${target}'s",'${target}','${lb}','${number}','${status}','${gil}'}
local LITS_ADD  = gFuncs.Lits{'${spell}','${ability}','${item}','${weapon_skill}','${abil}','${numb}',"${actor}'s",'${actor}',"${target}'s",'${target}','${lb}','${number}','${status}'}
local LITS_SPIKE_SIMP = gFuncs.Lits{'${spell}','${ability}','${item}','${weapon_skill}','${abil}','${numb}',"${actor}'s",'${target}',"${target}'s",'${actor}','${lb}','${number}','${status}'}
local LITS_SPIKE_FULL = gFuncs.Lits{'${spell}','${ability}','${item}','${weapon_skill}','${abil}','${numb}',"${actor}'s",'${actor}',"${target}'s",'${target}','${lb}','${number}','${status}'}

-- Perf: memoized string.find(template, '${lb}') per template string.
local lb_cache = {}
local function HasLineBreak(str)
    local r = lb_cache[str]
    if r == nil then
        r = string.find(str, '${lb}') and true or false
        lb_cache[str] = r
    end
    return r
end

-- MeebUI: the single hits of a merged round, shown after the total as an area spell shows each target's amount
-- ("188 hit > Target (100, 88)"). Only for lines whose number is damage or healing: a miss has nothing to list and
-- shadows, TP or a status id are not hits' amounts, so those keep [xN].
local HITS_SHOWN = 8
local function IsAmount(id)
    local r = res_actmsg[id]
    if r == nil or (r.color ~= 'D' and r.color ~= 'H') then return false end
    local f = gFuncs.SearchField(r[gProfileSettings.lang.msg_text])
    return f.number == true and not f.status
end
-- param of one hit as listed; a crit that shares the normal hits' line is marked
local function HitText(param, message)
    return (gProfileSettings.mode.condensecrits and message == 67) and param..'!' or tostring(param)
end

-- MeebUI: true when this target has lines besides its first action's (a hit and a crit, a hit and a miss). Joining it to
-- another target's line takes its name away, and those lines then stopped with an error.
local function MoreLines(v, category)
    for n, a in ipairs(v.actions) do
        if (n > 1 and a.message ~= 0) or (a.has_add_effect and a.add_effect_message ~= 0 and add_effect_valid[category])
        or (a.has_spike_effect and a.spike_effect_message ~= 0 and spike_effect_valid[category]) then return true end
    end
    return false
end

local DESPOIL_MSG = {[593] = 'Attack Down', [594] = 'Defense Down', [595] = 'Magic Atk. Down', [596] = 'Magic Def. Down', [597] = 'Evasion Down', [598] = 'Accuracy Down', [599] = 'Slow',};
local NAME_FIX = {['-'] = string.char(0x81,0x7C), [' '] = string.char(0x81,0x3F)};



actionhandlers.parse_action_packet = function(act)
    -- Constructing table from act to work with, gathering info
	act.actor = gActionHandlers.ActorParse(act.actor_id)
    act.action = gActionHandlers.SpellParse(act)
    act.actor.name = act.actor and act.actor.name and string.gsub(act.actor.name,'[- ]', NAME_FIX) --fix for ffxi chat splits on trusts with - and spaces
    targets_condensed = false

    if not act.action then
        if gProfileSettings.mode.show_debug_messages then
            print(chat.header('meebLog') .. chat.error("Received a packet with no action message."))
        end
        return act
    end

    for i, v in ipairs(act.targets) do
        v.target = {}
        v.target[1] = gActionHandlers.ActorParse(v.server_id)
        if #v.actions > 1 then
            for n, m in ipairs(v.actions) do
                if res_actmsg[m.message] then m.fields = gFuncs.SearchField(res_actmsg[m.message][gProfileSettings.lang.msg_text]) end
                if res_actmsg[m.add_effect_message] then m.add_effect_fields = gFuncs.SearchField(res_actmsg[m.add_effect_message][gProfileSettings.lang.msg_text]) end
                if res_actmsg[m.spike_effect_message] then m.spike_effect_fields = gFuncs.SearchField(res_actmsg[m.spike_effect_message][gProfileSettings.lang.msg_text]) end

                if m.param ~= nil and type(m.param) == "number" then
                    if gFuncs.ResString('buffs.names', m.param) ~= nil then
                        m.status = gFuncs.ResString('buffs.names', m.param, gProfileSettings.lang.internal)
                    end
                end
                if m.add_effect_param ~= nil and type(m.add_effect_param) == "number" then
                    if gFuncs.ResString('buffs.names', m.add_effect_param) ~= nil then
                        m.add_effect_status = gFuncs.ResString('buffs.names', m.add_effect_param, gProfileSettings.lang.internal)
                    end
                end
                if m.spike_effect_param ~= nil and type(m.spike_effect_param) == "number" then
                    if gFuncs.ResString('buffs.names', m.spike_effect_param) ~= nil then
                        m.spike_effects_status = gFuncs.ResString('buffs.names', m.spike_effect_param, gProfileSettings.lang.internal)
                    end
                end
                m.number = 1
                if m.has_add_effect then
                    m.add_effect_number = 1
                end
                if m.has_spike_effect then
                    m.spike_effect_number = 1
                end
                if not gFuncs.CheckFilter(act.actor, v.target[1], act.category, m.message) then
                    m.message = 0
                    m.add_effect_message = 0
                end
                if m.spike_effect_message ~= 0 and not gFuncs.CheckFilter(v.target[1], act.actor, act.category, m.message) then
                    m.spike_effect_message = 0
                end
                if gProfileSettings.mode.condensedamage and n > 1 then -- Damage/Action condensation within one target
                    for q=1, n-1 do
                        local r = v.actions[q]

                        if r.message ~= 0 and m.message ~= 0 then
                            if m.message == r.message or (gProfileSettings.mode.condensecrits and S_CRIT_MSG[m.message] and S_CRIT_MSG[r.message]) then
                                if (m.effect == r.effect) or (S_CRIT_MSG[m.message] and S_KICK_EFFECT[m.effect] and S_KICK_EFFECT[r.effect]) then -- combine kicks and crits
                                    if m.reaction == r.reaction then -- combine hits and guards
                                        r.number = r.number + 1
                                        r.hits = r.hits or { HitText(r.param, r.message) }
                                        r.hits[#r.hits + 1] = HitText(m.param, m.message)
                                        if not gProfileSettings.mode.sumdamage then
                                            r.cparam = (r.param + m.param > 0) and table.concat(r.hits, ', ') or nil
                                        end
                                            r.param = m.param + r.param
                                            if gProfileSettings.mode.condensecrits and m.message == 67 then
                                                r.message = m.message
                                                r.effect = m.effect
                                            end
                                            m.message = 0
                                    else
                                        --gFuncs.Error('Didn\'t condense: '..m.message..':'..r.message..' - '..m.effect..':'..r.effect..' - '..m.reaction..':'..r.reaction)
                                    end
                                else
                                    --gFuncs.Error('Didn\'t condense: '..m.message..':'..r.message..' - '..m.effect..':'..r.effect..' - '..m.reaction..':'..r.reaction)
                                end
                            else
                                --gFuncs.Error('Didn\'t condense: '..m.message..':'..r.message..' - '..m.effect..':'..r.effect..' - '..m.reaction..':'..r.reaction)
                            end
                        end
                        if m.has_add_effect and r.add_effect_message ~= 0 then
                            if m.add_effect_effect == r.add_effect_effect and m.add_effect_message == r.add_effect_message and m.add_effect_message ~= 0 then
                                r.add_effect_number = r.add_effect_number + 1
                                r.add_hits = r.add_hits or { r.add_effect_param }
                                r.add_hits[#r.add_hits + 1] = m.add_effect_param
                                if not gProfileSettings.mode.sumdamage then
                                    r.cadd_effect_param = (r.add_effect_param + m.add_effect_param > 0) and table.concat(r.add_hits, ', ') or nil
                                end
                                r.add_effect_param = m.add_effect_param + r.add_effect_param
                                m.add_effect_message = 0
                            end
                        end
                        if m.has_spike_effect and r.spike_effect_message ~= 0 then
                            if r.spike_effect_effect == r.spike_effect_effect and m.spike_effect_message == r.spike_effect_message and m.spike_effect_message ~= 0 then
                                r.spike_effect_number = r.spike_effect_number + 1
                                r.spike_hits = r.spike_hits or { r.spike_effect_param }
                                r.spike_hits[#r.spike_hits + 1] = m.spike_effect_param
                                if not gProfileSettings.mode.sumdamage then
                                    r.cspike_effect_param = (r.spike_effect_param + m.spike_effect_param > 0) and table.concat(r.spike_hits, ', ') or nil
                                end
                                r.spike_effect_param = m.spike_effect_param + r.spike_effect_param
                                m.spike_effect_message = 0
                            end
                        end
                    end
                end
            end
        else
            local tempact = v.actions[1]
            if res_actmsg[tempact.message] then tempact.fields = gFuncs.SearchField(res_actmsg[tempact.message][gProfileSettings.lang.msg_text]) end
            if res_actmsg[tempact.add_effect_message] then tempact.add_effect_fields = gFuncs.SearchField(res_actmsg[tempact.add_effect_message][gProfileSettings.lang.msg_text]) end
            if res_actmsg[tempact.spike_effect_message] then tempact.spike_effect_fields = gFuncs.SearchField(res_actmsg[tempact.spike_effect_message][gProfileSettings.lang.msg_text]) end

            if not gFuncs.CheckFilter(act.actor, v.target[1], act.category, tempact.message) then
                tempact.message = 0
                tempact.add_effect_message = 0
            end
            if tempact.spike_effect_message ~= 0 and not gFuncs.CheckFilter(v.target[1], act.actor, act.category, tempact.message) then
                tempact.spike_effect_message = 0
            end
            tempact.number = 1
            if tempact.has_add_effect and tempact.message ~= 674 then
                tempact.add_effect_number = 1
            end
            if tempact.has_spike_effect then
                tempact.spike_effect_number = 1
            end

            if tempact.param ~= nil and type(tempact.param) == "number" then
                if gFuncs.ResString('buffs.names', tempact.param) ~= nil then
                    tempact.status = gFuncs.ResString('buffs.names', tempact.param, gProfileSettings.lang.internal)
                end
            end
            if tempact.add_effect_param ~= nil and type(tempact.add_effect_param) == "number" then
                if gFuncs.ResString('buffs.names', tempact.add_effect_param) ~= nil then
                    tempact.add_effect_status = gFuncs.ResString('buffs.names', tempact.add_effect_param, gProfileSettings.lang.internal)
                end
            end
            if tempact.spike_effect_param ~= nil and type(tempact.spike_effect_param) == "number" then
                if gFuncs.ResString('buffs.names', tempact.spike_effect_param) ~= nil then
                    tempact.spike_effect_status = gFuncs.ResString('buffs.names', tempact.spike_effect_param, gProfileSettings.lang.internal)
                end
            end
        end
        if gProfileSettings.mode.condensetargets and i > 1 and not MoreLines(v, act.category) then
            for n=1, i-1 do
                local m = act.targets[n]
                if(v.actions[1].message == m.actions[1].message and v.actions[1].param == m.actions[1].param) or
                (message_map[m.actions[1].message] and message_map[m.actions[1].message]:contains(v.actions[1].message) and v.actions[1].param == m.actions[1].param) or
                (message_map[m.actions[1].message] and message_map[m.actions[1].message]:contains(v.actions[1].message) and v.actions[1].param == m.actions[1].param) then
                    m.target[#m.target+1] = v.target[1]
                    v.target[1] = nil
                    v.actions[1].message = 0
                elseif gProfileSettings.mode.simplify and gProfileSettings.mode.condenseamounts ~= false
                    and v.actions[1].message ~= 0 and v.target[1] ~= nil
                    and (v.actions[1].message == m.actions[1].message or (message_map[m.actions[1].message] and message_map[m.actions[1].message]:contains(v.actions[1].message)))
                    and res_actmsg[m.actions[1].message] ~= nil
                    and (res_actmsg[m.actions[1].message].color == 'D' or res_actmsg[m.actions[1].message].color == 'H') then
                    -- MeebUI: same action, different amounts (a Curaga, an area nuke): one line, each amount after its name
                    local a = m.actions[1]
                    if a.amts == nil then
                        a.amts = {}
                        for _, t in pairs(m.target) do a.amts[t] = a.param end
                    end
                    a.amts[v.target[1]] = v.actions[1].param
                    m.target[#m.target+1] = v.target[1]
                    v.target[1] = nil
                    v.actions[1].message = 0
                    break
                end
            end
        end
    end

    for i, v in pairs(act.targets) do
        for n, m in pairs(v.actions) do
            if m.message ~= 0 and res_actmsg[m.message] ~= nil then
                local col = res_actmsg[m.message].color
                local targ =  gActionHandlers.AssembleTargets(act.actor, v.target, act.category, m.message, nil, m.amts)
                local color = gActionHandlers.ColorFilt(col, v.target[1].server_id == gStatus.PlayerId)
                if gProfileSettings.lang.msg_text == 'jp' then
                    if m.reaction == 11 and act.category == 1 then m.simp_name = UTF8toSJIS:UTF8_to_SJIS_str_cnv('によって受け流された')
                    -- elseif m.reaction == 12 and act.category == 1 then m.simp_name = UTF8toSJIS:UTF8_to_SJIS_str_cnv('によってブロックされました')
                    elseif m.message == 1 and (act.category == 1 or act.category == 11) then m.simp_name = UTF8toSJIS:UTF8_to_SJIS_str_cnv('の攻撃')
                    elseif m.message == 15 then m.simp_name = UTF8toSJIS:UTF8_to_SJIS_str_cnv('ミス')
                    elseif m.message == 29 or m.message == 84 then m.simp_name = UTF8toSJIS:UTF8_to_SJIS_str_cnv('麻痺している')
                    elseif m.message == 30 then m.simp_name = UTF8toSJIS:UTF8_to_SJIS_str_cnv('期待される')
                    elseif m.message == 31 then m.simp_name = UTF8toSJIS:UTF8_to_SJIS_str_cnv('吸収された')
                    elseif m.message == 32 then m.simp_name = UTF8toSJIS:UTF8_to_SJIS_str_cnv('ダッジ')
                    elseif m.message == 67 and (act.category == 1 or act.category == 11) then m.simp_name = UTF8toSJIS:UTF8_to_SJIS_str_cnv('の攻撃クリティカル')
                    elseif m.message == 106 then m.simp_name = UTF8toSJIS:UTF8_to_SJIS_str_cnv('に脅迫')
                    elseif m.message == 153 then m.simp_name = act.action.name..UTF8toSJIS:UTF8_to_SJIS_str_cnv(' 失敗')
                    elseif m.message == 244 then m.simp_name = UTF8toSJIS:UTF8_to_SJIS_str_cnv('のかすめとるにミス')
                    elseif m.message == 282 then m.simp_name = UTF8toSJIS:UTF8_to_SJIS_str_cnv('によって回避')
                    elseif m.message == 373 then m.simp_name = UTF8toSJIS:UTF8_to_SJIS_str_cnv('つ吸収した')
                    elseif m.message == 352 then m.simp_name = UTF8toSJIS:UTF8_to_SJIS_str_cnv('遠撃')
                    elseif m.message == 353 then m.simp_name = UTF8toSJIS:UTF8_to_SJIS_str_cnv('クリティカル 遠撃')
                    elseif m.message == 354 then m.simp_name = UTF8toSJIS:UTF8_to_SJIS_str_cnv('ミス 遠撃')
                    elseif m.message == 576 then m.simp_name = UTF8toSJIS:UTF8_to_SJIS_str_cnv('遠撃 直撃')
                    elseif m.message == 577 then m.simp_name = UTF8toSJIS:UTF8_to_SJIS_str_cnv('遠撃 直撃')
                    elseif m.message == 157 then m.simp_name = UTF8toSJIS:UTF8_to_SJIS_str_cnv('の乱れ撃ち')
                    elseif m.message == 76 then m.simp_name = UTF8toSJIS:UTF8_to_SJIS_str_cnv('範囲内にターゲットがありません')
                    elseif m.message == 77 then m.simp_name = UTF8toSJIS:UTF8_to_SJIS_str_cnv('の散華')
                    elseif m.message == 360 then m.simp_name = act.action.name..UTF8toSJIS:UTF8_to_SJIS_str_cnv(' (JA リセット)')
                    elseif m.message == 426 or m.message == 427 then m.simp_name = 'Bust! '..act.action.name
                    elseif m.message == 435 or m.message == 436 then m.simp_name = act.action.name..' (JAs)'
                    elseif m.message == 437 or m.message == 438 then m.simp_name = act.action.name..UTF8toSJIS:UTF8_to_SJIS_str_cnv(' (JAs と TP)')
                    elseif m.message == 439 or m.message == 440 then m.simp_name = act.action.name..UTF8toSJIS:UTF8_to_SJIS_str_cnv(' (SPs, JAs, TP, と MP)')
                    elseif S_MB_MSG[m.message] then m.simp_name = UTF8toSJIS:UTF8_to_SJIS_str_cnv('マジックバースト! ')..act.action.name
                    elseif not act.action then
                        m.simp_name = ''
                        act.action = {}
                    else m.simp_name = act.action.name or ''
                    end
                else
                    if m.reaction == 11 and act.category == 1 then m.simp_name = 'parried by'
                    -- elseif m.reaction == 12 and act.category == 1 then m.simp_name = 'blocked by'
                    elseif m.message == 1 and (act.category == 1 or act.category == 11) then m.simp_name = 'hit'
                    elseif m.message == 15 then m.simp_name = 'missed'
                    elseif m.message == 29 or m.message == 84 then m.simp_name = 'is paralyzed'
                    elseif m.message == 30 then m.simp_name = 'anticipated by'
                    elseif m.message == 31 then m.simp_name = 'absorbed by'
                    elseif m.message == 32 then m.simp_name = 'dodged by'
                    elseif m.message == 67 and (act.category == 1 or act.category == 11) then m.simp_name = 'critical hit'
                    elseif m.message == 106 then m.simp_name = 'intimidated by'
                    elseif m.message == 153 then m.simp_name = act.action.name..' fails'
                    elseif m.message == 244 then m.simp_name = 'Mug fails'
                    elseif m.message == 282 then m.simp_name = 'evaded by'
                    elseif m.message == 373 then m.simp_name = 'absorbed by'
                    elseif m.message == 352 then m.simp_name = 'RA'
                    elseif m.message == 353 then m.simp_name = 'critical RA'
                    elseif m.message == 354 then m.simp_name = 'missed RA'
                    elseif m.message == 576 then m.simp_name = 'RA hit squarely'
                    elseif m.message == 577 then m.simp_name = 'RA struck true'
                    elseif m.message == 157 then m.simp_name = 'Barrage'
                    elseif m.message == 76 then m.simp_name = 'No targets within range'
                    elseif m.message == 77 then m.simp_name = 'Sange'
                    elseif m.message == 360 then m.simp_name = act.action.name..' (JA reset)'
                    elseif m.message == 426 or m.message == 427 then m.simp_name = 'Bust! '..act.action.name
                    elseif m.message == 435 or m.message == 436 then m.simp_name = act.action.name..' (JAs)'
                    elseif m.message == 437 or m.message == 438 then m.simp_name = act.action.name..' (JAs and TP)'
                    elseif m.message == 439 or m.message == 440 then m.simp_name = act.action.name..' (SPs, JAs, TP, and MP)'
                    elseif S_MB_MSG[m.message] then m.simp_name = 'Magic Burst! '..act.action.name
                    elseif not act.action then
                        m.simp_name = ''
                        act.action = {}
                    else m.simp_name = act.action.name or ''
                    end
                end
                
                -- Debuff Application Messages
                if gProfileSettings.mode.simplify and message_map[82]:contains(m.message) then
                    if gProfileSettings.lang.msg_text == 'jp' then
                        if m.param == 148 or m.param == 562 then
                            m.message = 237
                        end
                    else
                        if m.status == 'Evasion Down' then
                            m.message = 237
                        end
                        if m.status == 'addle' then m.status = 'addled'
                        elseif m.status == 'bind' then m.status = 'bound'
                        elseif m.status == 'blindness' then m.status = 'blinded'
                        elseif m.status == 'Inundation' then m.status = 'inundated'
                        elseif m.status == 'paralysis' then m.status = 'paralyzed'
                        elseif m.status == 'petrification' then m.status = 'petrified'
                        elseif m.status == 'poison' then m.status = 'poisoned'
                        elseif m.status == 'silence' then m.status = 'silenced'
                        elseif m.status == 'sleep' then m.status = 'asleep'
                        elseif m.status == 'slow' then m.status = 'slowed'
                        elseif m.status == 'stun' then m.status = 'stunned'
                        elseif m.status == 'weight' then m.status = 'weighed down'
                        end
                    end
                end
                
                -- Some messages uses the english log version of the buff
                if not gProfileSettings.mode.simplify and log_form_messages:contains(m.message) then
                    m.status = gFuncs.ResString('buffs.names_log', m.param, 2)
                end

                -- if m.message == 93 or m.message == 273 then m.status = gFuncs.ColorIt('Vanish', gProfileColor['statuscol']) end

                -- Special Message Handling
                if m.message == 93 or m.message == 273 then
                    m.status = gFuncs.ColorIt('Vanish', gProfileColor['statuscol'])
                elseif m.message == 522 and gProfileSettings.mode.simplify then
                    targ = targ..' ('.. gFuncs.ColorIt('stunned', gProfileColor['statuscol'])..')'
                elseif m.message == 416 and gProfileSettings.mode.simplify then
                    targ = targ..' ('..gFuncs.ColorIt('Magic Attack Boost and Magic Defense Boost', gProfileColor['statuscol'])..')'
                elseif m.message == 1023 and gProfileSettings.mode.simplify then
                    targ = targ..' ('..gFuncs.ColorIt('attacks and defenses enhanced', gProfileColor['statuscol'])..')'
                elseif m.message == 762 and gProfileSettings.mode.simplify then
                    targ = targ..' ('..gFuncs.ColorIt('all status parameters boosted', gProfileColor['statuscol'])..')'
                elseif m.message == 779 and gProfileSettings.mode.simplify then
                    targ = 'A barrier pulsates around '..targ
                elseif m.message == 780 and gProfileSettings.mode.simplify then
                    targ = 'Takes aim on '..targ
                elseif S_MISS_WSJA[m.message] and gProfileSettings.mode.simplify then
                    -- When you miss a WS or JA. Relevant for condensed battle.
                    m.status = 'Miss' --- This probably doesn't work due to the if a==nil statement below.
                elseif m.message == 653 or m.message == 654 then
                    m.status = gFuncs.ColorIt('Immunobreak', gProfileColor['statuscol'])
                elseif m.message == 655 or m.message == 656 then
                    m.status = gFuncs.ColorIt('Completely Resists', gProfileColor['statuscol'])
                elseif m.message == 85 or m.message == 284 then
                    if m.unknown == 2 then
                        m.status = gFuncs.ColorIt('Resists!', gProfileColor['statuscol'])
                    else
                        m.status = gFuncs.ColorIt('Resists', gProfileColor['statuscol'])
                    end
                elseif m.message == 351 then
                    m.status = gFuncs.ColorIt('status ailments', gProfileColor['statuscol'])
                    m.simp_name = gFuncs.ColorIt('remedy', gProfileColor['itemcol'])
                elseif S_NO_EFFECT[m.message] then
                    m.status = gFuncs.ColorIt('No effect', gProfileColor['statuscol']) -- The status code for "No Effect" is 255, so it might actually work without this line
                end
                if m.message == 188 then
                    m.simp_name = m.simp_name..' (Miss)'
                -- elseif m.message == 189 then
                    -- m.simp_name = m.simp_name..' (No Effect)'
                elseif S_TOO_FAR[m.message] then
                    m.simp_name = '(Too Far)'
                end
                local msg, numb = gActionHandlers.SimplifyMessage(m.message)
                if not gProfileSettings.mode.simplify and gProfileSettings.lang.msg_text == 'jp' then
                    msg = UTF8toSJIS:UTF8_to_SJIS_str_cnv(msg)
                end
                if not gProfileColor[act.actor.owner or act.actor.type] then
                    gFuncs.Error('Missing filter: '..tostring(act.actor.owner)..' '..tostring(act.actor.type))
                end
                local amount = (m.message == 674 and m.add_effect_param or m.cparam or m.param)
                if m.amts then   -- MeebUI: the total of the condensed amounts
                    amount = 0
                    for _, t in pairs(v.target) do amount = amount + (tonumber(m.amts[t] or m.param) or 0) end
                end
                if m.fields.status then numb = m.status else numb = gActionHandlers.PrefSuf(amount, m.message,act.actor.damage, col) end

                if msg and m.message == 70 and not gProfileSettings.mode.simplify and gProfileSettings.lang.msg_text ~= 'jp' then -- fix pronoun on parry
                    if v.target[1].race == 0 then
                        msg = msg:gsub(' his ', ' her ')
                    elseif female_races:contains(v.target[1].race) then
                        msg = msg:gsub(' his ', ' her ')
                    end
                end

                local count = ''
                if m.message == 377 and act.actor_id == gStatus.PlayerId then
                    parse_quantity = true
                    item_quantity.id = act.action.item2_id
                    count = '${count}'
                end

                if not gProfileSettings.mode.simplify and gProfileSettings.lang.msg_text ~= 'jp' then
                    if col == 'D' or grammar_numb_msg:contains(m.message) then
                        msg = gFuncs.GrammaticalNumberFix(msg, (m.cparam or m.param), m.message)
                    end
                    if act.action.item_id or act.action.item2_id then
                        msg = gFuncs.ItemArticleFix(act.action.item_id, act.action.item2_id, msg)
                    end
                    if common_nouns:contains(act.actor.id) then
                        msg = gFuncs.ActorNoun(msg)
                    end
                    if plural_entities:contains(act.actor.id) then
                        msg = gFuncs.PluralActor(msg, m.message)
                    end
                    if targets_condensed or plural_entities:contains(v.target[1].server_id) then
                        msg = gFuncs.PluralTarget(msg, m.message)
                    end
                end

                local roll = gProfileSettings.mode.showrollinfo and act.category == 6 and UTF8toSJIS:UTF8_to_SJIS_str_cnv(corsair_rolls[gProfileSettings.lang.msg_text][act.param] and corsair_rolls[gProfileSettings.lang.msg_text][act.param][m.param] or '') or ''
                local reaction_lookup = reaction_offsets[act.category] and (m.reaction - reaction_offsets[act.category]) or 0
                local has_line_break = HasLineBreak(res_actmsg[m.message][gProfileSettings.lang.msg_text])
                local prefix = (not has_line_break or gProfileSettings.mode.simplify) and gActionHandlers.GetPrefix(act.category, m.effect, m.message, m.unknown, reaction_lookup) or ''
                local prefix2 = has_line_break and gActionHandlers.GetPrefix(act.category, m.effect, m.message, m.unknown, reaction_lookup) or ''
                local tag = gActionHandlers.MakeCondesedamageNumber(m.number, m.message, m.hits, v.target, m.param)
                local to = v.target   -- (MeebUI: whose effect wears off, for meebChat's line colours)
                local v = SUB_VALS
                v[1] = act.action.spell or 'ERROR 111'
                v[2] = gFuncs.ColorIt(act.action.ability or 'ERROR 112',gProfileColor.abilcol)
                v[3] = gFuncs.ColorIt(act.action.item or 'ERROR 113',gProfileColor.itemcol)
                v[4] = count..gFuncs.ColorIt(act.action.item2 or 'ERROR 121',gProfileColor.itemcol)
                v[5] = act.action.weapon_skill or 'ERROR 114'
                v[6] = m.simp_name or 'ERROR 115'
                v[7] = numb..roll or 'ERROR 116'
                v[8] = gFuncs.ColorIt(act.actor.name or 'ERROR 117',gProfileColor[act.actor.owner or act.actor.type])..'\'s'..act.actor.owner_name
                v[9] = gFuncs.ColorIt(act.actor.name or 'ERROR 117',gProfileColor[act.actor.owner or act.actor.type])..act.actor.owner_name
                v[10] = targ
                v[11] = targ
                v[12] = '\7'..prefix2
                v[13] = (act.action.number or m.param)..roll
                v[14] = m.status or 'ERROR 120'
                v[15] = m.param..' gil'
                local message = prefix..( gFuncs.CleanMsg(gFuncs.Subst((msg or tostring(m.message)), LITS_MAIN, v), m.message))..tag
                if m.message == 377 and act.actor_id == gStatus.PlayerId then
                    gFuncs.SendDelayedMessage:bind1(color):bind1(message):bind1(gGlyph(act.category, m.message, m.unknown)):once(0.5)
                else
                    gEmit(color, message, gGlyph(act.category, m.message, m.unknown), to)
                end
                if not non_block_messages:contains(m.message) then
                    m.message = 0
                end
            end
            if m.has_add_effect and m.add_effect_message ~= 0 and add_effect_valid[act.category] then
                local targ = gActionHandlers.AssembleTargets(act.actor, v.target, act.category, m.add_effect_message, m.has_add_effect)
                local col = res_actmsg[m.add_effect_message].color
                local color = gActionHandlers.ColorFilt(col, v.target[1].server_id == gStatus.PlayerId)
                if m.add_effect_message > 287 and m.add_effect_message < 303 then m.simp_add_name = UTF8toSJIS:UTF8_to_SJIS_str_cnv(skillchain_arr[gProfileSettings.lang.msg_text][m.add_effect_message-287])
                elseif m.add_effect_message > 384 and m.add_effect_message < 399 then m.simp_add_name = UTF8toSJIS:UTF8_to_SJIS_str_cnv(skillchain_arr[gProfileSettings.lang.msg_text][m.add_effect_message-384])
                elseif m.add_effect_message > 766 and m.add_effect_message < 769 then m.simp_add_name = UTF8toSJIS:UTF8_to_SJIS_str_cnv(skillchain_arr[gProfileSettings.lang.msg_text][m.add_effect_message-752])
                elseif m.add_effect_message > 768 and m.add_effect_message < 771 then m.simp_add_name = UTF8toSJIS:UTF8_to_SJIS_str_cnv(skillchain_arr[gProfileSettings.lang.msg_text][m.add_effect_message-754])
                elseif m.add_effect_message == 603 then m.simp_add_name = 'AE: TH'
                elseif m.add_effect_message == 605 then m.simp_add_name = 'AE: Death'
                elseif m.add_effect_message == 776 then m.simp_add_name = 'AE: Chainbound'
                else m.simp_add_name = 'AE'
                end
                local msg, numb = gActionHandlers.SimplifyMessage(m.add_effect_message)
                if not gProfileSettings.mode.simplify and gProfileSettings.lang.msg_text == 'jp' then
                    msg = UTF8toSJIS:UTF8_to_SJIS_str_cnv(msg)
                end

                if not gProfileSettings.mode.simplify and gProfileSettings.lang.msg_text ~= 'jp' then
                    if col == 'D' or grammar_numb_msg:contains(m.add_effect_message) then
                        msg = gFuncs.GrammaticalNumberFix(msg, (m.cparam or m.param), m.add_effect_message)
                    end
                    if common_nouns:contains(act.actor.id) then
                        msg = gFuncs.ActorNoun(msg)
                    end
                    if plural_entities:contains(act.actor.id) then
                        msg = gFuncs.PluralActor(msg, m.add_effect_message)
                    end
                    if targets_condensed or plural_entities:contains(v.target[1].server_id) then
                        msg = gFuncs.PluralTarget(msg, m.add_effect_message)
                    end
                end
                if m.add_effect_fields.status then numb = m.add_effect_status else numb = gActionHandlers.PrefSuf((m.cadd_effect_param or m.add_effect_param), m.add_effect_message, act.actor.damage, col) end
                if not act.action then
                    --AshitaCore:GetChatManager():AddChatMessage(color, false, 'act.action==nil : '..m.message..' - '..m.add_effect_message..' - '..msg)
                else
                    local tag = gActionHandlers.MakeCondesedamageNumber(m.add_effect_number, m.add_effect_message, m.add_hits, v.target, m.add_effect_param)
                    local v = SUB_VALS
                    v[1] = act.action.spell or 'ERROR 127'
                    v[2] = act.action.ability or 'ERROR 128'
                    v[3] = act.action.item or 'ERROR 129'
                    v[4] = act.action.weapon_skill or 'ERROR 130'
                    v[5] = m.simp_add_name or act.action.name or 'ERROR 131'
                    v[6] = numb or 'ERROR 132'
                    v[7] = gFuncs.ColorIt(act.actor.name,gProfileColor[act.actor.owner or act.actor.type])..'\'s'..act.actor.owner_name
                    v[8] = gFuncs.ColorIt(act.actor.name,gProfileColor[act.actor.owner or act.actor.type])..act.actor.owner_name
                    v[9] = targ
                    v[10] = targ
                    v[11] = '\7'
                    v[12] = m.add_effect_param
                    v[13] = m.add_effect_status or 'ERROR 178'
                    gEmit(color, (gFuncs.CleanMsg(gFuncs.Subst(msg, LITS_ADD, v), m.add_effect_message))..tag, gGlyph(act.category, m.add_effect_message))
                    if not non_block_messages:contains(m.add_effect_message) then
                        m.add_effect_message = 0
                    end
                end
            end
            if m.has_spike_effect and m.spike_effect_message ~= 0 and spike_effect_valid[act.category] then
                local targ = gActionHandlers.AssembleTargets(act.actor, v.target, act.category, m.spike_effect_message, m.has_spike_effect)
                local col = res_actmsg[m.spike_effect_message].color
                local color = gActionHandlers.ColorFilt(col, act.actor.id == gStatus.PlayerId)

                local actor = act.actor
                if m.spike_effect_message == 14 then
                    m.simp_spike_name = 'from counter'
                elseif S_COUNTER[m.spike_effect_message] then
                    m.simp_spike_name = 'counter'
                    actor = v.target[1] --Counter dmg is done by the target, fix for coloring the dmg
                elseif m.spike_effect_message == 592 then
                    m.simp_spike_name = 'missed counter'
                elseif m.spike_effect_message == 536 then
                    m.simp_spike_name = 'retaliation'
                    actor = v.target[1] --Retaliation dmg is done by the target, fix for coloring the dmg
                elseif m.spike_effect_message == 535 then
                    m.simp_spike_name = 'from retaliation'
                else
                    m.simp_spike_name = 'spikes'
                    actor = v.target[1] --Spikes dmg is done by the target, fix for coloring the dmg
                end

                local msg = gActionHandlers.SimplifyMessage(m.spike_effect_message)
                if not gProfileSettings.mode.simplify and gProfileSettings.lang.msg_text == 'jp' then
                    msg = UTF8toSJIS:UTF8_to_SJIS_str_cnv(msg)
                end
                if not gProfileSettings.mode.simplify and gProfileSettings.lang.msg_text ~= 'jp' then
                    if col == 'D' or grammar_numb_msg:contains(m.spike_effect_message) then
                        msg = gFuncs.GrammaticalNumberFix(msg, (m.cparam or m.param), m.spike_effect_message)
                    end
                    if common_nouns:contains(act.actor.id) then
                        msg = gFuncs.ActorNoun(msg)
                    end
                    if plural_entities:contains(act.actor.id) then
                        msg = gFuncs.PluralActor(msg, m.spike_effect_message)
                    end
                    if targets_condensed or plural_entities:contains(v.target[1].server_id) then
                        msg = gFuncs.PluralTarget(msg, m.spike_effect_message)
                    end
                end
                if m.spike_effect_fields.status then numb = m.spike_effect_status else numb = gActionHandlers.PrefSuf((m.cspike_effect_param or m.spike_effect_param), m.spike_effect_message, actor.damage, col) end
                local tag = gActionHandlers.MakeCondesedamageNumber(m.spike_effect_number, m.spike_effect_message, m.spike_hits, v.target, m.spike_effect_param)
                local v = SUB_VALS
                v[1] = act.action.spell or 'ERROR 142'
                v[2] = act.action.ability or 'ERROR 143'
                v[3] = act.action.item or 'ERROR 144'
                v[4] = act.action.weapon_skill or 'ERROR 145'
                v[5] = m.simp_spike_name or act.action.name or 'ERROR 146'
                v[6] = numb or 'ERROR 147'
                v[7] = gFuncs.ColorIt(act.actor.name,gProfileColor[act.actor.owner or act.actor.type])..'\'s'..act.actor.owner_name
                v[8] = gFuncs.ColorIt(act.actor.name,gProfileColor[act.actor.owner or act.actor.type])..act.actor.owner_name
                v[9] = targ
                v[10] = targ
                v[11] = '\7'
                v[12] = m.spike_effect_param
                v[13] = m.spike_effect_status or 'ERROR 150'
                gEmit(color, (gFuncs.CleanMsg(gFuncs.Subst(msg, gProfileSettings.mode.simplify and LITS_SPIKE_SIMP or LITS_SPIKE_FULL, v), m.spike_effect_message))..tag, gGlyph(nil, m.spike_effect_message))
                if not non_block_messages:contains(m.spike_effect_message) then
                    m.spike_effect_message = 0
                end
            end
        end
    end
    return act
end

-- Perf: FFI bit reader/writer for the packed 0x28 layout.
-- Bit order is LSB-first (XiPackets header 'id:9, size:7' bitfield; atom0s bitreader.lua;
-- the old assemble_bit_packed writer), i.e. what ashita.bits.unpack_be returned here.
local ffi = require('ffi');
local band, bor, bnot, lshift, rshift = bit.band, bit.bor, bit.bnot, bit.lshift, bit.rshift;
local u8p = ffi.typeof('const uint8_t*');

local function rbits(p, nbits, off, len)
    local val, mul = 0, 1;
    local byte, shift = rshift(off, 3), band(off, 7);
    while len > 0 do
        local take = 8 - shift;
        if take > len then take = len; end
        if off < nbits then
            val = val + band(rshift(p[byte], shift), lshift(1, take) - 1) * mul;
        end
        mul = mul * lshift(1, take);
        len = len - take;
        off = off + take;
        byte = byte + 1;
        shift = 0;
    end
    return val;
end

-- len <= 17 for every field written here.
local function wbits(p, val, off, len)
    val = band(val, lshift(1, len) - 1);
    local byte, shift = rshift(off, 3), band(off, 7);
    while len > 0 do
        local take = 8 - shift;
        if take > len then take = len; end
        local m = lshift(lshift(1, take) - 1, shift);
        p[byte] = bor(band(p[byte], bnot(m)), band(lshift(val, shift), m));
        val = rshift(val, take);
        len = len - take;
        byte = byte + 1;
        shift = 0;
    end
end

local act_buf_size = 1024;
local act_buf = ffi.new('uint8_t[?]', act_buf_size);

-- Perf: copy the original packet and rewrite only the fields parse_action_packet can change
-- (effect, param, message, add/spike param+message). Every other field round-trips to the
-- same bits, so output is identical to the old full repack. Oversized values are masked to
-- the field width (old code carried them into the next field).
actionhandlers.ActToString = function(original,act)
    if type(act) ~= 'table' then return act end

    if type(act.size) ~= 'number' or type(act.actor_id) ~= 'number' or type(act.target_count) ~= 'number'
    or type(act.category) ~= 'number' or type(act.param) ~= 'number' or type(act.unknown) ~= 'number'
    or type(act.recast) ~= 'number' then
        gFuncs.Error('Act to String Failed: Invalid Act table returned.')
        return false
    end

    local tc = act.target_count
    local final = (tc > 0) and act.targets[tc].offset_end or 150
    local olen = #original
    local packed_len = math.ceil(final / 8)
    local out_len = (packed_len > olen) and packed_len or olen
    if out_len > act_buf_size then
        act_buf_size = out_len
        act_buf = ffi.new('uint8_t[?]', act_buf_size)
    end
    local buf = act_buf
    ffi.fill(buf, out_len, 0)
    ffi.copy(buf, original, olen)

    for i = 1, tc do
        local t = act.targets[i]
        for n = 1, t.action_count do
            local a = t.actions[n]
            local os = a.offset_start
            if type(a.effect) ~= 'number' or type(a.param) ~= 'number' or type(a.message) ~= 'number' then
                gFuncs.Error('Act to String Failed: Invalid Act table returned.')
                return false
            end
            wbits(buf, a.effect, os + 17, 4)
            wbits(buf, a.param, os + 27, 17)
            wbits(buf, a.message, os + 44, 10)
            local o = os + 86
            if a.has_add_effect then
                if type(a.add_effect_param) ~= 'number' or type(a.add_effect_message) ~= 'number' then
                    gFuncs.Error('Act to String Failed: Invalid Act table returned.')
                    return false
                end
                wbits(buf, a.add_effect_param, o + 10, 17)
                wbits(buf, a.add_effect_message, o + 27, 10)
                o = o + 37
            end
            if a.has_spike_effect then
                if type(a.spike_effect_param) ~= 'number' or type(a.spike_effect_message) ~= 'number' then
                    gFuncs.Error('Act to String Failed: Invalid Act table returned.')
                    return false
                end
                wbits(buf, a.spike_effect_param, o + 11, 14)
                wbits(buf, a.spike_effect_message, o + 25, 10)
            end
        end
    end

    -- Zero the unused high bits of the last partial byte (matches old behavior).
    local rem = band(final, 7)
    if rem > 0 then
        buf[packed_len - 1] = band(buf[packed_len - 1], lshift(1, rem) - 1)
    end

    return ffi.string(buf, out_len)
end

-- Perf: direct FFI bit reads on the packet string (no per-field table conversion/C calls).
actionhandlers.StringToAct = function(packet)
    local act_table = {}
    if string.byte(packet) ~= 0x28 then
        return act_table
    end
    local p = ffi.cast(u8p, packet)
    local nb = #packet * 8
    act_table['size'] = rbits(p, nb, 32, 8)
    act_table['actor_id'] = rbits(p, nb, 40, 32)
	act_table['actor_index'] = struct.unpack('L', packet, 0x05 + 1);
    act_table['target_count'] = rbits(p, nb, 72, 10)
    act_table['category'] = rbits(p, nb, 82, 4)
    act_table['param'] = rbits(p, nb, 86, 16)
	act_table['msg'] = rbits(p, nb, 230, 10);
    act_table['unknown'] = rbits(p, nb, 102, 16)
    act_table['recast'] = rbits(p, nb, 118, 32)
    act_table['targets'] = {}

    local offset = 150
    for i = 1, act_table.target_count do
        local target = {}
        target['offset_start']                   = offset
        target['server_id']                      = rbits(p, nb, offset,     32)
        target['action_count']                   = rbits(p, nb, offset+32,   4)
        target['actions'] = {}
        offset = offset + 36
        for n = 1, target.action_count do
            local action = {}
            action['offset_start']               = offset
            action['reaction']                   = rbits(p, nb, offset,     5)
            action['animation']                  = rbits(p, nb, offset+5,  12)
            action['effect']                     = rbits(p, nb, offset+17,  4)
            action['stagger']                    = rbits(p, nb, offset+21,  3)
            action['knockback']                  = rbits(p, nb, offset+24,  3)
            action['param']                      = rbits(p, nb, offset+27, 17)
            action['message']                    = rbits(p, nb, offset+44, 10)
            action['unknown']                    = rbits(p, nb, offset+54, 31)
            action['has_add_effect']             = rbits(p, nb, offset+85,  1) == 1
            offset = offset + 86
            if action.has_add_effect then
                action['add_effect_animation']   = rbits(p, nb, offset,     6)
                action['add_effect_effect']      = rbits(p, nb, offset+6,   4)
                action['add_effect_param']       = rbits(p, nb, offset+10, 17)
                action['add_effect_message']     = rbits(p, nb, offset+27, 10)
                offset = offset + 37
            end
            action['has_spike_effect']           = rbits(p, nb, offset,     1) == 1
            offset = offset + 1
            if action.has_spike_effect then
                action['spike_effect_animation'] = rbits(p, nb, offset,     6)
                action['spike_effect_effect']    = rbits(p, nb, offset+6,   4)
                action['spike_effect_param']     = rbits(p, nb, offset+10, 14)
                action['spike_effect_message']   = rbits(p, nb, offset+24, 10)
                offset = offset + 34
            end
            action['offset_end']                 = offset
            target['actions'][n] = action
        end
        target['offset_end'] = offset
        act_table['targets'][i] = target
    end

    return act_table
end

actionhandlers.PrefSuf = function (param, msg_ID, actor_dmg, col)
    -- (MeebUI) a heal amount (colour H) takes the healer's heal colour (mydmg -> myheal ...), only when one is set:
    -- 0 leaves it the game's own healing colour, as before
    local heal = (col == 'H' and type(actor_dmg) == 'string') and tonumber(gProfileColor[(actor_dmg:gsub('dmg$', 'heal'))]) or nil
    if heal ~= nil and heal <= 0 then heal = nil end
    local outstr = (col == 'D' or dmg_drain_msg:contains(msg_ID)) and gFuncs.ColorIt(tostring(param), gProfileColor[actor_dmg])
        or (heal ~= nil and gFuncs.ColorIt(tostring(param), heal)) or tostring(param)
    local msg = res_actmsg[msg_ID] or nil
    if msg then
        if msg.prefix then
            outstr = msg.prefix..' '..outstr
        end
        if msg.suffix then
            if msg.suffix == 'shadow' and param ~= 1 then
                outstr = outstr..' shadows'
            elseif msg.suffix == 'Petra' and param ~= 1 then
                outstr = outstr..' Petras'
            elseif msg.suffix == 'effects disappears' and param ~= 1 then
                outstr = outstr..' effects disappear'
            elseif msg_ID == 641 then
                outstr = outstr..' 1 attribute drained'
            elseif msg.suffix == 'attributes drained' and param == 1 then
                outstr = outstr..' attribute drained'
            elseif msg.suffix == 'status effect drained' and param ~= 1 then
                outstr = outstr..' status effects drained'
            elseif msg.suffix == 'status ailments disappears' and param ~= 1 then
                outstr = outstr..' status ailments disappear'
            elseif msg.suffix == 'status ailments absorbed' and param == 1 then
                outstr = outstr..' status ailment absorbed'
            elseif msg.suffix == 'status ailments healed' and param == 1 then
                outstr = outstr..' status ailment healed'
            elseif msg.suffix == 'status benefits absorbed' and param == 1 then
                outstr = outstr..' status benefit absorbed'
            elseif msg.suffix == 'status effects removed' and param == 1 then
                outstr = outstr..' status effect removed'
            elseif msg.suffix == 'magic effects drained' and param == 1 then
                outstr = outstr..' magic effect drained'
            elseif msg.suffix == 'magical effects received' and param == 1 then
                outstr = outstr..' magical effect received'
            elseif msg.suffix == 'magical effects copied' and param == 1 then
                outstr = outstr..' magical effect copied'
            else
                outstr = outstr..' '..msg.suffix
            end
        end
    end
    return outstr
end


actionhandlers.SimplifyMessage = function (msg_ID)
    local msg = res_actmsg[msg_ID][gProfileSettings.lang.msg_text]
    local fields = gFuncs.SearchField(msg)

    if gProfileSettings.mode.simplify and not S_SIMP_EXCLUDE[msg_ID] then
        -- SearchField returns a shared cached table; copy before modifying.
        local copy = {}
        for k, v in pairs(fields) do copy[k] = v end
        fields = copy

        if S_SIMP_STATUS[msg_ID] then
            fields.status = true
        end
        if msg_ID == 31 or msg_ID == 798 or msg_ID == 799 then
            fields.actor = true
        end
        if (msg_ID > 287 and msg_ID < 303) or (msg_ID > 384 and msg_ID < 399) or (msg_ID > 766 and msg_ID < 771) or S_SIMP_ABILITY[msg_ID] then
            fields.ability = true
        end

        if S_DESPOIL_STEAL[msg_ID] then
            fields.ability = true
            fields.item = true
        end

        if S_ACTOR_TARGET[msg_ID] then
            fields.actor  = true
            fields.target = true
        end

        if msg_ID == 139 then
            fields.number = true
        end

        if gProfileSettings.text.line_full and fields.number and fields.target and fields.actor then
            msg = gProfileSettings.text.line_full
        elseif gProfileSettings.text.line_aoebuff and fields.status and fields.target then --and fields.actor then -- and (fields.spell or fields.ability or fields.item or fields.weapon_skill) then
            msg = gProfileSettings.text.line_aoebuff
        elseif gProfileSettings.text.line_item and fields.item2 then
            if fields.number then
                msg = gProfileSettings.text.line_itemnum
            else
                msg = gProfileSettings.text.line_item
            end
        elseif gProfileSettings.text.line_steal and fields.item and fields.ability then
            if S_DESPOIL[msg_ID] then
                msg = gProfileSettings.text.line_steal..''..string.char(0x07)..'AE: '..gFuncs.ColorIt(DESPOIL_MSG[msg_ID], gProfileColor['statuscol'])
            else
                msg = gProfileSettings.text.line_steal
            end
        elseif gProfileSettings.text.line_nonumber and not fields.number then
            msg = gProfileSettings.text.line_nonumber
        elseif gProfileSettings.text.line_aoe and msg_ID == 264 then
            msg = gProfileSettings.text.line_aoe
        elseif gProfileSettings.text.line_noactor and not fields.actor and (fields.spell or fields.ability or fields.item or fields.weapon_skill) then
            msg = gProfileSettings.text.line_noactor
        elseif gProfileSettings.text.line_noability and not fields.actor then
            msg = gProfileSettings.text.line_noability
        elseif gProfileSettings.text.line_notarget and fields.actor and fields.number then
            if msg_ID == 798 then -- Maneuver message
                msg = gProfileSettings.text.line_notarget..'%'
            elseif msg_ID == 799 then -- Maneuver message with overload
                msg = gProfileSettings.text.line_notarget..'% (${actor} overloaded)'
            else
                msg = gProfileSettings.text.line_notarget
            end
        end
    end
    return msg
end

actionhandlers.AssembleTargets = function (actor, targs, category, msg, add_effect, amts)
    local targets = {}
    local samename = {}
    local total = 0
    for i, v in pairs(targs) do
        -- Done in two loops so that the ands and commas don't get out of place.
        -- This loop filters out unwanted targets.
        if gFuncs.CheckFilter(actor, v, category, msg) or gFuncs.CheckFilter(v, actor, category, msg) then
            if samename[v.name] and gProfileSettings.mode.condensetargetname then
                samename[v.name] = samename[v.name] + 1
            else
                targets[#targets+1] = v
                samename[v.name] = 1
            end
            total = total + 1
        end
        if add_effect then break end
    end
    local out_str
    if gProfileSettings.mode.targetnumber and total > 1 then
        out_str =  '('..total..') '   -- MeebUI: ( ) so it isn't read as an auto-translate phrase
    else
        out_str = ''
    end

    for i, v in pairs(targets) do
        local name = string.gsub(v.name,' ', string.char(0x81,0x3F)) --fix for ffxi chat splits on space
        local article = ''
        if gProfileSettings.lang.msg_text ~= 'jp' then
            article = common_nouns:contains(v.id) and (not gProfileSettings.mode.simplify or msg == 206) and 'The ' or ''
        end
        local numb = gProfileSettings.mode.condensetargetname and samename[v.name] > 1 and ' ('..samename[v.name]..')' or ''
        if amts and amts[v] ~= nil then numb = numb..' '..tostring(amts[v]) end   -- MeebUI: this target's amount
        if i == 1 then
            name = gFuncs.ColorIt(name, gProfileColor[v.owner or v.type])..v.owner_name
            if samename[v.name] > 1 then
                targets_condensed = true
            else
                if (not gProfileSettings.mode.simplify or msg == 206) and #targets == 1 and string.find(res_actmsg[msg][gProfileSettings.lang.msg_text], '${target}\'s') then
                    name = gFuncs.ColorIt(name, gProfileColor[v.owner or v.type])..(plural_entities:contains(v.id) and '\'' or '\'s')..v.owner_name
                end
                targets_condensed = false
            end
            out_str = out_str..article..name..numb
        else
            targets_condensed = true
            name = gFuncs.ColorIt(name, gProfileColor[v.owner or v.type])..v.owner_name
            out_str = gFuncs.Conjunctions(out_str, article..name..numb, #targets, i)
        end
    end
    out_str =  string.gsub(out_str,'-', string.char(0x81,0x7C)) --fix for ffxi chat splits on trusts with -
    return out_str
end

-- The end of a merged line: each hit after the total, " (100, 88)" (MeebUI), else " [xN]". hits: this line's amounts
-- (nil: nothing merged). With the total off the line already lists them. A line for several targets keeps [xN]: the
-- hits here are only the first target's. Every hit 0 (total 0): nothing worth listing, the line ends as it is (dev 12-24).
actionhandlers.MakeCondesedamageNumber = function (number, message, hits, targets, total)
    if not (gProfileSettings.mode.swingnumber and gProfileSettings.mode.condensedamage and 1 < number) then return '' end
    if hits == nil or #targets ~= 1 or not IsAmount(message) then return ' [x'..number..']' end
    if total == 0 or not gProfileSettings.mode.sumdamage then return '' end
    local n = #hits
    if n <= HITS_SHOWN then return ' ('..table.concat(hits, ', ')..')' end
    return ' ('..table.concat(hits, ', ', 1, HITS_SHOWN)..', +'..(n - HITS_SHOWN)..' more)'
end

actionhandlers.ActorParse = function(actor_id)
    local actor_table = gFuncs.GetEntityByServerId(actor_id)
    local actor_name, typ, dmg, owner, filt, owner_name

    if actor_table == nil then
        if gProfileSettings.mode.show_debug_messages then
            return {name= ('{Debug ID: %s}'):fmt(actor_id), id=actor_id, is_npc= true, type='debug', damage= 'otherdmg', filter= 'others', owner= 'other', owner_name='', race= 0}
        else
            return {name='{Unknown}', id=actor_id, is_npc= true, type='debug', damage= 'otherdmg', filter= 'others', owner= 'other', owner_name='', race= 0}
        end
    end

    local spawnFlags = actor_table.SpawnFlags;
    if (bit.band(spawnFlags, 0x200) == 0x200) then
        typ = 'p0';
        filt = 'me';
        dmg = 'mydmg';
    elseif (bit.band(spawnFlags, 0x04) == 0x04) then
        typ = gFuncs.GetPartyType(actor_id);
        filt = 'party';
        dmg = 'partydmg';
    elseif (bit.band(spawnFlags, 0x08) == 0x08) then
        typ = gFuncs.GetPartyType(actor_id);
        filt = 'alliance';
        dmg = 'allydmg';
    elseif (bit.band(spawnFlags, 0x01) == 1) then
        typ = 'other'
        filt = 'others'
        dmg = 'otherdmg'
    elseif (bit.band(spawnFlags, 0x10) == 0x10) then
        typ = 'mob'
        filt = 'monsters'
        dmg = 'mobdmg'

        if gProfileFilter.enemies then
            -- If you are in Domain Invasion, or a Reive, or various other places
            -- then all monsters should be considered enemies.
            if gFuncs.InDomain() then
                filt = 'enemies'
            else
                local claimStatus = bit.band(actor_table.ClaimStatus, 0xFFFFFFFFFF);
                if gFuncs.PartySlot(claimStatus) ~= nil then
                    filt = 'enemies'
                end
            end
        end
    else
        -- Pets, fellows and other NPCs. Old check `bit.band(spawnFlags, 0x100)` was always
        -- truthy (0 is true in Lua), so the fellow branch never ran.
        typ = 'other_pets'
        filt = 'other_pets'
        owner = 'other'
        dmg = 'otherdmg'

        -- Pets/fellows use dynamic indexes (Battlemod: index > 1791 = 0x6FF), so skip the
        -- 2304-entity owner scan for everything else.
        local idx = actor_table.TargetIndex
        if idx ~= nil and idx > 0x6FF then
            local ownerEntity, is_fellow = gFuncs.FindOwner(idx);
            if ownerEntity then
                if (ownerEntity.ServerId == gStatus.PlayerId) then
                    typ = is_fellow and 'my_fellow' or 'my_pet'
                    filt = typ
                    dmg = 'mydmg'
                end
                owner = gFuncs.GetPartyType(ownerEntity.ServerId);
                if gProfileSettings.mode.showpetownernames then
                    owner_name = ' ('..gFuncs.ColorIt(ownerEntity.Name, gProfileColor[owner or typ])..') ';
                end
            end
        end
    end
    
    if actor_table.MonstrosityName ~= ' ' then
        actor_name = actor_table.Name
    else
        actor_name = actor_table.MonstrosityName
    end

    return {name = actor_name, id = actor_id, is_npc=(bit.band(spawnFlags, 0x01) ~= 1), type = typ, damage = dmg, filter = filt, owner = (owner or nil), owner_name = (owner_name or ''), race = actor_table.Race}
end

actionhandlers.SpellParse = function (act)
    local spell, abil_ID, effect_val = {}
    -- If the target returns nil, will return No MSG instad of crashing.
    -- This is a bandaid
    if(act.targets[1] == nil) then
        return false;
    end
    local msg_ID = act.targets[1].actions[1].message

    if S_CAT_789[act.category] then
        abil_ID = act.targets[1].actions[1].param
    elseif S_CAT_PARAM[act.category] then
        abil_ID = act.param
        effect_val = act.targets[1].actions[1].param
    end

    if act.category == 1 then
        spell.data = {Name = {1, 2}}
        spell.data.Name[1] = 'hit'
        spell.data.Name[2] = UTF8toSJIS:UTF8_to_SJIS_str_cnv('の攻撃')
    elseif act.category == 2 and act.category == 12 then
        if msg_ID == 77 then
            spell.data = get_job_ability[171] -- Sange
            if spell.data then
                spell.name = gFuncs.ColorIt(spell.data.Name[gProfileSettings.lang.object], gProfileColor.abilcol)
            end
        elseif msg_ID == 157 then
            spell.data = get_job_ability[60] -- Barrage
            if spell.data then
                spell.name = gFuncs.ColorIt(spell.data.Name[gProfileSettings.lang.object], gProfileColor.abilcol)
            end
        else
            spell.data = {Name = {1, 2}}
            spell.data.Name[1] = 'Ranged Attack'
            spell.data.Name[2] = UTF8toSJIS:UTF8_to_SJIS_str_cnv('の遠隔攻撃')
        end
    elseif msg_ID == 673 then
        spell.data = {Name = {1, 2}}
        spell.data.Name[1] = 'Mweya Plasm'
        spell.data.Name[2] = UTF8toSJIS:UTF8_to_SJIS_str_cnv('スピリットプラスム')
    elseif msg_ID == 105 then
        spell.data = {Name = {1, 2}}
        spell.data.Name[1] = 'Experience Points'
        spell.data.Name[2] = UTF8toSJIS:UTF8_to_SJIS_str_cnv('経験値を')
    else
        if not res_actmsg[msg_ID] then
            if S_CAT_48[act['category']] then
                spell.data = get_spell[abil_ID]
            elseif S_CAT_61415[act['category']] or S_CAT_713[act['category']] and false then
                spell.data = get_job_ability[abil_ID] -- May have to correct for charmed pets some day, but I'm not sure there are any monsters with TP moves that give no message.
            elseif S_CAT_3711[act['category']] then
                if abil_ID < 256 then
                    spell.data = get_weapon_skill[abil_ID] -- May have to correct for charmed pets some day, but I'm not sure there are any monsters with TP moves that give no message.
                else
                    spell.data = get_mon_ability[abil_ID]
                end
            elseif S_CAT_59[act['category']] then
                spell.data = get_item[abil_ID]
            else
                spell.data = {none = tostring(msg_ID)} -- Debugging
            end
            return spell
        end

        local fields = gFuncs.SearchField(res_actmsg[msg_ID][gProfileSettings.lang.msg_text])

        if fields.spell then
            spell.data = get_spell[abil_ID]
            if spell.data then
                spell.name = gFuncs.ColorIt(spell.data.Name[gProfileSettings.lang.object], act.actor.type == 'mob' and gProfileColor.mobspellcol or gProfileColor.spellcol)
                spell.spell = gFuncs.ColorIt(spell.data.Name[gProfileSettings.lang.object], act.actor.type == 'mob' and gProfileColor.mobspellcol or gProfileColor.spellcol)
            end
        elseif fields.ability then
            spell.data = get_job_ability[abil_ID]
            if spell.data then
                spell.name = gFuncs.ColorIt(spell.data.Name[gProfileSettings.lang.object], gProfileColor.abilcol)
                spell.ability = gFuncs.ColorIt(spell.data.Name[gProfileSettings.lang.object], gProfileColor.abilcol)
                if msg_ID == 139 then
                    spell.number = 'Nothing'
                end
            end
        elseif fields.weapon_skill then
            if abil_ID > 256 then -- WZ_RECOVER_ALL is used by chests in Limbus
                spell.data = get_mon_ability[abil_ID]
                if not spell.data then
                    spell.data = {Name = {1, 2}}
                    spell.data.Name[1] = 'Special Attack'
                    spell.data.Name[2] = UTF8toSJIS:UTF8_to_SJIS_str_cnv('必殺技')
                end
            elseif abil_ID <= 256 then
                spell.data = get_weapon_skill[abil_ID]
            end
            if spell.data then
                spell.name = gFuncs.ColorIt(spell.data.Name[gProfileSettings.lang.object], act.actor.type == 'mob' and gProfileColor.mobwscol or gProfileColor.wscol)
                spell.weapon_skill = gFuncs.ColorIt(spell.data.Name[gProfileSettings.lang.object], act.actor.type == 'mob' and gProfileColor.mobwscol or gProfileColor.wscol)
            end
        elseif msg_ID == 303 then
            spell.data = get_job_ability[74] -- Divine Seal
            if spell.data then
                spell.name = gFuncs.ColorIt(spell.data.Name[gProfileSettings.lang.object], gProfileColor.abilcol)
                spell.ability = gFuncs.ColorIt(spell.data.Name[gProfileSettings.lang.object], gProfileColor.abilcol)
            end
        elseif msg_ID == 304 then
            spell.data = get_job_ability[75] -- Elemental Seal
            if spell.data then
                spell.name = gFuncs.ColorIt(spell.data.Name[gProfileSettings.lang.object], gProfileColor.abilcol)
                spell.ability = gFuncs.ColorIt(spell.data.Name[gProfileSettings.lang.object], gProfileColor.abilcol)
            end
        elseif msg_ID == 305 then
            spell.data = get_job_ability[76] -- Trick Attack
            if spell.data then
                spell.name = gFuncs.ColorIt(spell.data.Name[gProfileSettings.lang.object], gProfileColor.abilcol)
                spell.ability = gFuncs.ColorIt(spell.data.Name[gProfileSettings.lang.object], gProfileColor.abilcol)
            end
        elseif msg_ID == 311 or msg_ID == 312 then
            spell.data = get_job_ability[79] -- Cover
            if spell.data then
                spell.name = gFuncs.ColorIt(spell.data.Name[gProfileSettings.lang.object], gProfileColor.abilcol)
                spell.ability = gFuncs.ColorIt(spell.data.Name[gProfileSettings.lang.object], gProfileColor.abilcol)
            end
        elseif msg_ID == 240 or msg_ID == 241 then
            spell.data = get_job_ability[43] -- Hide
            if spell.data then
                spell.name = gFuncs.ColorIt(spell.data.Name[gProfileSettings.lang.object], gProfileColor.abilcol)
                spell.ability = gFuncs.ColorIt(spell.data.Name[gProfileSettings.lang.object], gProfileColor.abilcol)
            end
        end

        if fields.item then
            if S_DESPOIL_STEAL[msg_ID] then
                local item_article = not gProfileSettings.mode.simplify and gFuncs.AddItemArticle(effect_val) or ''

                spell.item = gFuncs.ColorIt(get_item[effect_val].LogNameSingular[gProfileSettings.lang.object] and item_article..get_item[effect_val].LogNameSingular[gProfileSettings.lang.object] or item_article..get_item[effect_val].Name[gProfileSettings.lang.object], gProfileColor.itemcol)
                spell.item_id = abil_ID
            else
                spell.data = get_item[abil_ID]
                local item_article = not gProfileSettings.mode.simplify and gFuncs.AddItemArticle(spell.data.Id) or ''
                if spell.data then
                    spell.name = gFuncs.ColorIt(spell.data.LogNameSingular[gProfileSettings.lang.object] and item_article..spell.data.LogNameSingular[gProfileSettings.lang.object] or item_article..spell.data.Name[gProfileSettings.lang.object], gProfileColor.itemcol)
                    spell.item = gFuncs.ColorIt(spell.data.LogNameSingular[gProfileSettings.lang.object] and item_article..spell.data.LogNameSingular[gProfileSettings.lang.object] or item_article..spell.data.Name[gProfileSettings.lang.object], gProfileColor.itemcol)
                    spell.item_id = abil_ID
                end
            end
        end

        if fields.item2 then
            local item_article = not gProfileSettings.mode.simplify and gFuncs.AddItemArticle(effect_val) or ''
            local tempspell = (msg_ID == 377 or msg_ID == 674) and get_item[effect_val] and get_item[effect_val].LogNamePlural[gProfileSettings.lang.object] and get_item[effect_val].LogNamePlural[gProfileSettings.lang.object] or get_item[effect_val].LogNameSingular[gProfileSettings.lang.object] and item_article..get_item[effect_val].LogNameSingular[gProfileSettings.lang.object] or item_article..get_item[effect_val].Name[gProfileSettings.lang.object]
            spell.item2 = gFuncs.ColorIt(tempspell, gProfileColor.itemcol)
            spell.item2_id = effect_val
            if fields.number then
                spell.number = act.targets[1].actions[1].add_effect_param
            end
        end
    end

    if spell.data and not spell.name then spell.name = spell.data.Name[gProfileSettings.lang.object] end
    return spell
end

actionhandlers.ColorFilt = function (col, is_me)
    --Used to convert situational colors from the resources into real colors
    --Depends on whether or not the target is you, the same as using in-game colors
    -- Returns a color code for chat parsing
    -- Does not currently support a Debuff/Buff distinction
    if col == 'D' then -- Damage
        if is_me then
            return 28
        else
            return 20
        end
    elseif col == 'M' then -- Misses
        if is_me then
            return 29
        else
            return 21
        end
    elseif col == 'H' then -- Healing
        if is_me then
            return 30
        else
            return 22
        end
    elseif col == 'B' then -- Beneficial effects
        if is_me then
            return 56
        else
            return 60
        end
    elseif col == 'DB' then -- Detrimental effects (I don't know how I'd split these)
        if is_me then
            return 57
        else
            return 61
        end
    elseif col == 'R' then -- Resists
        if is_me then
            return 59
        else
            return 63
        end
    else
        return col
    end
end

actionhandlers.GetPrefix = function (category, effect, message, unknown, reaction_lookup)
    local prefix = (S_CAT_PREFIX[category] == true) and (bit.band(unknown,1)==1 and 'Cover! ' or '')
                    ..(bit.band(unknown,4)==4 and 'Magic Burst! ' or '') --Used on Swipe/Lunge MB
                    ..(bit.band(unknown,8)==8 and 'Immunobreak! ' or '') --Unused? Displayed directly on message
                    ..(gProfileSettings.mode.showcritws and bit.band(effect,2)==2 and S_CAT_CRITWS[category] and message~=67 and 'Critical Hit! ' or '') --Unused? Crits have their own message
                    ..(gProfileSettings.mode.showblocks and reaction_lookup == 4 and 'Blocked! ' or '')
                    ..(gProfileSettings.mode.showguards and reaction_lookup == 2 and 'Guarded! ' or '')
                    ..(reaction_lookup == 3 and S_CAT_PARRY[category] and 'Parried! ' or '') --Unused? They are send the same as missed
    return prefix
end

return actionhandlers;