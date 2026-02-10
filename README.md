
## Core Concepts
- Fungible token: `fitcoin` defined with `define-fungible-token`.
- Activity log: Users submit activity points (e.g., steps/distance/duration mapped to points).
- Reward schedule: Points convert to tokens using a tiered multiplier with daily caps.
- Claim flow: Users submit activity, then claim tokens based on unclaimed points.
- Access control: Contract owner can pause, configure caps, multipliers, and reset user data if needed.

## Roles
- Contract owner: The contract deployer; can configure parameters and pause/unpause.
- Users: Any principal can record activity and claim rewards they earned.

## Data Model
- Variables
  - `contract-owner` (principal)
  - `paused` (bool)
  - `base-reward` (uint): base tokens per point
  - `tier-1-threshold` (uint), `tier-1-mult` (uint)
  - `tier-2-threshold` (uint), `tier-2-mult` (uint)
  - `daily-cap` (uint): max points counted per user per UTC day
  - `max-supply` (uint), `total-minted` (uint)
- Maps
  - `user-points`: principal -> total accumulated points
  - `user-claimed-points`: principal -> points already rewarded
  - `daily-points`: (principal, day-id) -> points recorded that day
  - `user-metadata`: optional nickname and last activity timestamp

## Flow
1. User calls `submit-activity` with a `points` value.
   - Enforces `paused == false`, non-zero points, and daily cap.
   - Adds to `user-points`, `daily-points`, and updates metadata.
2. User calls `claim-reward`.
   - Computes unclaimed points.
   - Applies tiered multipliers to determine token amount.
   - Checks `max-supply` against `total-minted`, mints via `ft-mint?`.

## Safety & Guardrails
- Pausable contract to halt reward actions in emergencies.
- Strict input validation and safe arithmetic using `is-ok` checks.
- No external calls; purely self-contained state and token logic.

## Development
- Requires Clarinet.
- Commands
  - `clarinet check` — typecheck and lint contracts
  - `clarinet console` — REPL for manual tests

## Testing Ideas (optional)
- Record activity, verify unclaimed points and claim results.
- Ensure daily cap enforcement.
- Pause/unpause behavior.
- Max supply limit.

## License
MIT
