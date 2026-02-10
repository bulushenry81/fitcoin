;; FitCoin - Fitness Reward Token
;; Simple, self-contained fungible token rewards for exercise milestones.
;; No cross-contract calls, no traits. Pure Clarity primitives.

(define-fungible-token fitcoin)

;; --------------------------------------------
;; Constants and Error Codes
;; --------------------------------------------
(define-constant err-not-owner u100)
(define-constant err-paused u101)
(define-constant err-zero u102)
(define-constant err-daily-cap u103)
(define-constant err-nothing-to-claim u104)
(define-constant err-max-supply u105)
(define-constant err-already-initialized u106)
(define-constant err-overflow u107)

(define-constant blocks-per-day u144)       ;; approximate blocks per day (for demo day id)

;; --------------------------------------------
;; Data Variables
;; --------------------------------------------
(define-data-var contract-owner (optional principal) none)
(define-data-var paused bool false)

(define-data-var base-reward uint u1)          ;; tokens per point base
(define-data-var tier-1-threshold uint u100)   ;; inclusive cap of tier 1 points chunk
(define-data-var tier-1-mult uint u1)          ;; multiplier for tier 1
(define-data-var tier-2-threshold uint u500)   ;; inclusive cap of tier 2 boundary
(define-data-var tier-2-mult uint u2)          ;; multiplier for tier 2 chunk
(define-data-var tier-3-mult uint u3)          ;; multiplier beyond tier 2

(define-data-var daily-cap uint u1000)         ;; max counted points per user per day

(define-data-var max-supply uint u1000000000)  ;; cap total supply
(define-data-var total-minted uint u0)

;; --------------------------------------------
;; Data Maps
;; --------------------------------------------
(define-map user-points { user: principal } { total: uint })
(define-map user-claimed-points { user: principal } { claimed: uint })
(define-map daily-points { user: principal, day: uint } { points: uint })
(define-map user-metadata { user: principal }
  { nickname: (optional (buff 32)), last-activity: uint })

;; --------------------------------------------
;; Helpers: Ownership and Pausing
;; --------------------------------------------
(define-private (is-owner (who principal))
  (match (var-get contract-owner)
    owner-opt (is-eq owner-opt who)
    false))

(define-private (ensure-owner (who principal))
  (if (is-owner who)
      (ok true)
      (err err-not-owner)))

(define-read-only (get-owner)
  (var-get contract-owner))

(define-read-only (get-paused)
  (var-get paused))

;; --------------------------------------------
;; Helpers: Math
;; --------------------------------------------
(define-private (safe-add (a uint) (b uint))
  (let ((c (+ a b)))
    (if (< c a) (err err-overflow) (ok c))))


(define-private (min-u (a uint) (b uint)) (if (< a b) a b))
(define-private (max-u (a uint) (b uint)) (if (> a b) a b))

;; --------------------------------------------
;; Admin Functions
;; --------------------------------------------
(define-public (bootstrap)
  (begin
    (if (is-some (var-get contract-owner))
        (err err-already-initialized)
        (let ((dummy (var-set contract-owner (some tx-sender))))
          (ok tx-sender)))))

(define-public (pause)
  (begin
    (try! (ensure-owner tx-sender))
    (var-set paused true)
    (ok true)))

(define-public (unpause)
  (begin
    (try! (ensure-owner tx-sender))
    (var-set paused false)
    (ok true)))

(define-public (set-params
    (new-base uint)
    (t1 uint)
    (m1 uint)
    (t2 uint)
    (m2 uint)
    (m3 uint)
    (new-daily-cap uint)
    (new-max-supply uint))
  (begin
    (try! (ensure-owner tx-sender))
    (var-set base-reward new-base)
    (var-set tier-1-threshold t1)
    (var-set tier-1-mult m1)
    (var-set tier-2-threshold t2)
    (var-set tier-2-mult m2)
    (var-set tier-3-mult m3)
    (var-set daily-cap new-daily-cap)
    (var-set max-supply new-max-supply)
    (ok true)))

(define-public (owner-mint (recipient principal) (amount uint))
  (begin
    (try! (ensure-owner tx-sender))
    (try! (enforce-not-paused))
    (try! (enforce-supply-limit amount))
    (try! (ft-mint? fitcoin amount recipient))
    (var-set total-minted (+ (var-get total-minted) amount))
    (ok amount)))

;; --------------------------------------------
;; User Functions
;; --------------------------------------------
(define-public (set-nickname (name (optional (buff 32))))
  (let ((rec (map-get? user-metadata { user: tx-sender })))
    (if (is-some rec)
        (begin
          (map-set user-metadata { user: tx-sender }
            { nickname: name,
              last-activity: (get last-activity (unwrap! rec (err u999))) })
          (ok true))
        (begin
          (map-set user-metadata { user: tx-sender }
            { nickname: name, last-activity: u0 })
          (ok true)))))

(define-public (submit-activity (day uint) (points uint))
  (begin
    (try! (enforce-not-paused))
    (if (is-eq points u0) (err err-zero)
      (let (
            (today (match (map-get? daily-points { user: tx-sender, day: day }) d (get points d) u0)))
        (if (> (+ today points) (var-get daily-cap))
            (err err-daily-cap)
            (begin
              ;; update daily points
              (map-set daily-points { user: tx-sender, day: day }
                { points: (+ today points) })
              ;; update total points
              (let ((prev (get total (default-to {total: u0}
                            (map-get? user-points { user: tx-sender })))) )
                (map-set user-points { user: tx-sender } { total: (+ prev points) }))
              ;; update metadata
              (let ((meta (map-get? user-metadata { user: tx-sender })))
                (if (is-some meta)
                    (map-set user-metadata { user: tx-sender }
                      { nickname: (get nickname (unwrap! meta (err u998))),
                        last-activity: day })
                    (map-set user-metadata { user: tx-sender }
                      { nickname: none, last-activity: day })))
              (ok (+ today points))))))))

(define-public (claim-reward)
  (begin
    (try! (enforce-not-paused))
    (let (
          (total (get total (default-to {total: u0}
                        (map-get? user-points { user: tx-sender })))) )
      (let ((claimed (get claimed (default-to {claimed: u0}
                        (map-get? user-claimed-points { user: tx-sender })))) )
        (if (<= total claimed)
            (err err-nothing-to-claim)
            (let ((unclaimed (- total claimed)))
              (let ((amount (calc-reward-amount unclaimed)))
                (try! (enforce-supply-limit amount))
                (try! (ft-mint? fitcoin amount tx-sender))
                (map-set user-claimed-points { user: tx-sender } { claimed: total })
                (var-set total-minted (+ (var-get total-minted) amount))
                (ok amount))))))))

(define-public (transfer (recipient principal) (amount uint))
  (ft-transfer? fitcoin amount tx-sender recipient)
)

;; --------------------------------------------
;; Enforcement Helpers
;; --------------------------------------------
(define-private (enforce-not-paused)
  (if (var-get paused) (err err-paused) (ok true)))

(define-private (enforce-supply-limit (amount uint))
  (let ((new-total (+ (var-get total-minted) amount)))
    (if (> new-total (var-get max-supply)) (err err-max-supply) (ok true))))

;; --------------------------------------------
;; Reward Calculation
;; --------------------------------------------
;; Piecewise linear tiers: apply multipliers per-chunk inside thresholds
;; amount = base * [ p1*m1 + p2*m2 + p3*m3 ]
;; where p1 = min(points, t1)
;;       p2 = min(max(points - t1, 0), t2 - t1)
;;       p3 = max(points - t2, 0)

(define-read-only (preview-reward (points uint))
  (calc-reward-amount points))

(define-private (calc-reward-amount (points uint))
  (let (
        (t1 (var-get tier-1-threshold))
        (t2 (var-get tier-2-threshold))
        (m1 (var-get tier-1-mult))
        (m2 (var-get tier-2-mult))
        (m3 (var-get tier-3-mult))
        (base (var-get base-reward)))
    (let (
          (p1 (min-u points t1))
          (rem1 (max-u (- points t1) u0))
          (mid-span (max-u (- t2 t1) u0))
          (p2 (min-u (max-u (- points t1) u0) (max-u (- t2 t1) u0)))
          (rem2 (max-u (- points t2) u0))
          (p3 (max-u (- points t2) u0)))
      (let (
            (term1 (* (* base p1) m1))
            (term2 (* (* base p2) m2))
            (term3 (* (* base p3) m3)))
        (+ (+ term1 term2) term3)))))

;; --------------------------------------------
;; Views (Read-Only)
;; --------------------------------------------
(define-read-only (get-config)
  { owner: (var-get contract-owner),
    paused: (var-get paused),
    base: (var-get base-reward),
    t1: (var-get tier-1-threshold),
    m1: (var-get tier-1-mult),
    t2: (var-get tier-2-threshold),
    m2: (var-get tier-2-mult),
    m3: (var-get tier-3-mult),
    daily-cap: (var-get daily-cap),
    max-supply: (var-get max-supply),
    total-minted: (var-get total-minted) })

(define-read-only (get-user (user principal))
  (let ((total (get total (default-to {total: u0}
                    (map-get? user-points { user: user })))) )
    (let ((claimed (get claimed (default-to {claimed: u0}
                    (map-get? user-claimed-points { user: user })))) )
      { total: total,
        claimed: claimed,
        unclaimed: (if (> total claimed) (- total claimed) u0),
        nickname: (get nickname (default-to {nickname: none, last-activity: u0}
                     (map-get? user-metadata { user: user }))),
        last-activity: (get last-activity (default-to {nickname: none, last-activity: u0}
                           (map-get? user-metadata { user: user }))) })))

(define-read-only (get-day-points (user principal) (day uint))
  (match (map-get? daily-points { user: user, day: day }) d (get points d) u0))

(define-read-only (get-token-info)
  { symbol: "FIT",
    name: "FitCoin",
    decimals: u6,
    supply: (var-get total-minted),
    max-supply: (var-get max-supply) })

;; --------------------------------------------
;; End of contract
;; --------------------------------------------
