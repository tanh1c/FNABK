--!strict
-- SURV-03/04: host confirmation after a server-timed announcement.
local Proposal = {}
export type State = { sequence: number, pending: { id: number, building: string, host: number, readyAt: number, expiresAt: number }? }

function Proposal.new(): State
	return { sequence = 0, pending = nil }
end

-- Clears a proposal nobody confirmed in time (40s after it began). Returns true when it expired.
function Proposal.expire(state: State, now: number): boolean
	local pending = state.pending
	if not pending or type(now) ~= "number" or now ~= now or now < pending.expiresAt then return false end
	state.pending = nil
	return true
end

function Proposal.begin(state: State, building: string, host: number, now: number): number?
	Proposal.expire(state, now)
	if state.pending or type(building) ~= "string" or building == "" or type(host) ~= "number"
		or host == 0 or host % 1 ~= 0 or type(now) ~= "number" or now ~= now or math.abs(now) == math.huge then return nil end
	state.sequence += 1
	state.pending = { id = state.sequence, building = building, host = host, readyAt = now + 10, expiresAt = now + 40 }
	return state.sequence
end

function Proposal.confirm(state: State, id: number, actor: number, now: number): string?
	local pending = state.pending
	if not pending or id ~= pending.id or actor ~= pending.host or type(now) ~= "number" or now ~= now or now < pending.readyAt then return nil end
	if now >= pending.expiresAt then state.pending = nil; return nil end
	state.pending = nil
	return pending.building
end

function Proposal.cancel(state: State)
	state.pending = nil
end

-- The proposed host may refuse the matching proposal.
function Proposal.decline(state: State, id: number, actor: number): boolean
	local pending = state.pending
	if not pending or id ~= pending.id or actor ~= pending.host then return false end
	state.pending = nil
	return true
end

return table.freeze(Proposal)
