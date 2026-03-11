(define-constant ERR_NOT_AUTHORIZED u100)
(define-constant ERR_POLL_NOT_FOUND u101)
(define-constant ERR_POLL_ENDED u102)
(define-constant ERR_POLL_NOT_ENDED u103)
(define-constant ERR_ALREADY_VOTED u104)
(define-constant ERR_INVALID_COMMIT u105)
(define-constant ERR_REVEAL_PERIOD_ENDED u106)
(define-constant ERR_COMMIT_PERIOD_ENDED u107)
(define-constant ERR_NOT_IN_REVEAL_PHASE u108)
(define-constant ERR_INVALID_REVEAL u109)
(define-constant ERR_ALREADY_REVEALED u110)
(define-constant ERR_INVALID_DELEGATE u111)
(define-constant ERR_DELEGATE_NOT_ELIGIBLE u112)
(define-constant ERR_DELEGATION_EXISTS u113)
(define-constant ERR_CANNOT_DELEGATE_TO_SELF u114)

(define-data-var poll-counter uint u0)
(define-data-var contract-owner principal tx-sender)

(define-map polls uint {
    question: (string-ascii 256),
    options: (list 10 (string-ascii 64)),
    creator: principal,
    start-height: uint,
    commit-end-height: uint,
    reveal-end-height: uint,
    total-votes: uint,
    is-finalized: bool
})

(define-map poll-votes {poll-id: uint, voter: principal} {
    commitment: (buff 32),
    revealed: bool,
    vote-option: uint,
    nonce: uint
})

(define-map poll-tallies {poll-id: uint, option: uint} uint)

(define-map voter-eligibility {poll-id: uint, voter: principal} bool)

(define-map poll-delegations {poll-id: uint, delegator: principal} principal)

(define-map poll-metadata uint (string-utf8 256))

(define-private (set-single-voter-eligibility (poll-id uint) (voter principal))
    (map-set voter-eligibility {poll-id: poll-id, voter: voter} true))

(define-private (set-voter-eligibility (poll-id uint) (voters (list 100 principal)))
    (fold set-voter-for-poll voters poll-id))

(define-private (set-voter-for-poll (voter principal) (poll-id uint))
    (begin
        (map-set voter-eligibility {poll-id: poll-id, voter: voter} true)
        poll-id))

(define-public (create-poll 
    (question (string-ascii 256))
    (options (list 10 (string-ascii 64)))
    (commit-duration uint)
    (reveal-duration uint)
    (eligible-voters (list 100 principal)))
    (let ((poll-id (+ (var-get poll-counter) u1))
          (current-height stacks-block-height)
          (commit-end (+ current-height commit-duration))
          (reveal-end (+ commit-end reveal-duration)))
        (asserts! (is-eq tx-sender (var-get contract-owner)) (err ERR_NOT_AUTHORIZED))
        (asserts! (> (len options) u0) (err ERR_INVALID_COMMIT))
        (asserts! (<= (len options) u10) (err ERR_INVALID_COMMIT))
        
        (map-set polls poll-id {
            question: question,
            options: options,
            creator: tx-sender,
            start-height: current-height,
            commit-end-height: commit-end,
            reveal-end-height: reveal-end,
            total-votes: u0,
            is-finalized: false
        })
        
        (set-voter-eligibility poll-id eligible-voters)
        (var-set poll-counter poll-id)
        (ok poll-id)))

(define-public (add-eligible-voters (poll-id uint) (new-voters (list 100 principal)))
    (let ((poll-data (unwrap! (map-get? polls poll-id) (err ERR_POLL_NOT_FOUND)))
          (current-height stacks-block-height))
        (asserts! (is-eq tx-sender (get creator poll-data)) (err ERR_NOT_AUTHORIZED))
        (asserts! (<= current-height (get commit-end-height poll-data)) (err ERR_COMMIT_PERIOD_ENDED))
        (set-voter-eligibility poll-id new-voters)
        (ok true)))

(define-public (submit-commitment (poll-id uint) (commitment (buff 32)))
    (let ((poll-data (unwrap! (map-get? polls poll-id) (err ERR_POLL_NOT_FOUND)))
          (current-height stacks-block-height))
        (asserts! (default-to false (map-get? voter-eligibility {poll-id: poll-id, voter: tx-sender})) 
                  (err ERR_NOT_AUTHORIZED))
        (asserts! (<= current-height (get commit-end-height poll-data)) 
                  (err ERR_COMMIT_PERIOD_ENDED))
        (asserts! (is-none (map-get? poll-votes {poll-id: poll-id, voter: tx-sender})) 
                  (err ERR_ALREADY_VOTED))
        
        (map-set poll-votes {poll-id: poll-id, voter: tx-sender} {
            commitment: commitment,
            revealed: false,
            vote-option: u0,
            nonce: u0
        })
        (ok true)))

(define-public (reveal-vote (poll-id uint) (vote-option uint) (nonce uint))
    (let ((poll-data (unwrap! (map-get? polls poll-id) (err ERR_POLL_NOT_FOUND)))
          (vote-data (unwrap! (map-get? poll-votes {poll-id: poll-id, voter: tx-sender}) 
                             (err ERR_INVALID_COMMIT)))
          (current-height stacks-block-height)
          (computed-commitment (compute-commitment vote-option nonce tx-sender)))
        
        (asserts! (> current-height (get commit-end-height poll-data)) 
                  (err ERR_NOT_IN_REVEAL_PHASE))
        (asserts! (<= current-height (get reveal-end-height poll-data)) 
                  (err ERR_REVEAL_PERIOD_ENDED))
        (asserts! (not (get revealed vote-data)) 
                  (err ERR_ALREADY_REVEALED))
        (asserts! (is-eq (get commitment vote-data) computed-commitment) 
                  (err ERR_INVALID_REVEAL))
        (asserts! (< vote-option (len (get options poll-data))) 
                  (err ERR_INVALID_REVEAL))
        
        (map-set poll-votes {poll-id: poll-id, voter: tx-sender} {
            commitment: (get commitment vote-data),
            revealed: true,
            vote-option: vote-option,
            nonce: nonce
        })
        
        (let ((current-tally (default-to u0 (map-get? poll-tallies {poll-id: poll-id, option: vote-option}))))
            (map-set poll-tallies {poll-id: poll-id, option: vote-option} (+ current-tally u1)))
        
        (map-set polls poll-id (merge poll-data {total-votes: (+ (get total-votes poll-data) u1)}))
        (ok true)))

(define-private (compute-commitment (vote-option uint) (nonce uint) (voter principal))
    (keccak256 (concat
        (concat (unwrap-panic (to-consensus-buff? vote-option))
                (unwrap-panic (to-consensus-buff? nonce)))
        (unwrap-panic (to-consensus-buff? voter)))))

(define-public (delegate-vote (poll-id uint) (delegate principal))
    (let ((poll-data (unwrap! (map-get? polls poll-id) (err ERR_POLL_NOT_FOUND)))
          (current-height stacks-block-height))
        (asserts! (not (is-eq tx-sender delegate)) (err ERR_CANNOT_DELEGATE_TO_SELF))
        (asserts! (default-to false (map-get? voter-eligibility {poll-id: poll-id, voter: tx-sender}))
                  (err ERR_NOT_AUTHORIZED))
        (asserts! (default-to false (map-get? voter-eligibility {poll-id: poll-id, voter: delegate}))
                  (err ERR_DELEGATE_NOT_ELIGIBLE))
        (asserts! (<= current-height (get commit-end-height poll-data))
                  (err ERR_COMMIT_PERIOD_ENDED))
        (asserts! (is-none (map-get? poll-votes {poll-id: poll-id, voter: tx-sender}))
                  (err ERR_ALREADY_VOTED))
        (asserts! (is-none (map-get? poll-delegations {poll-id: poll-id, delegator: tx-sender}))
                  (err ERR_DELEGATION_EXISTS))

        (map-set poll-delegations {poll-id: poll-id, delegator: tx-sender} delegate)
        (ok true)))

(define-public (revoke-delegation (poll-id uint))
    (let ((poll-data (unwrap! (map-get? polls poll-id) (err ERR_POLL_NOT_FOUND)))
          (current-height stacks-block-height))
        (asserts! (is-some (map-get? poll-delegations {poll-id: poll-id, delegator: tx-sender}))
                  (err ERR_INVALID_DELEGATE))
        (asserts! (<= current-height (get commit-end-height poll-data))
                  (err ERR_COMMIT_PERIOD_ENDED))

        (map-delete poll-delegations {poll-id: poll-id, delegator: tx-sender})
        (ok true)))

(define-public (finalize-poll (poll-id uint))
    (let ((poll-data (unwrap! (map-get? polls poll-id) (err ERR_POLL_NOT_FOUND)))
          (current-height stacks-block-height))
        (asserts! (is-eq tx-sender (get creator poll-data)) (err ERR_NOT_AUTHORIZED))
        (asserts! (> current-height (get reveal-end-height poll-data)) (err ERR_POLL_NOT_ENDED))
        (asserts! (not (get is-finalized poll-data)) (err ERR_POLL_ENDED))
        
        (map-set polls poll-id (merge poll-data {is-finalized: true}))
        (ok true)))

(define-public (finalize-poll-open (poll-id uint))
    (let ((poll-data (unwrap! (map-get? polls poll-id) (err ERR_POLL_NOT_FOUND)))
          (current-height stacks-block-height))
        (asserts! (> current-height (get reveal-end-height poll-data)) (err ERR_POLL_NOT_ENDED))
        (asserts! (not (get is-finalized poll-data)) (err ERR_POLL_ENDED))
        (map-set polls poll-id (merge poll-data {is-finalized: true}))
        (ok true)))

(define-read-only (get-poll (poll-id uint))
    (map-get? polls poll-id))

(define-public (set-poll-metadata (poll-id uint) (metadata (string-utf8 256)))
    (let ((poll-data (unwrap! (map-get? polls poll-id) (err ERR_POLL_NOT_FOUND))))
        (asserts! (is-eq tx-sender (get creator poll-data)) (err ERR_NOT_AUTHORIZED))
        (map-set poll-metadata poll-id metadata)
        (ok true)))

(define-read-only (get-poll-metadata (poll-id uint))
    (map-get? poll-metadata poll-id))

(define-read-only (get-poll-results (poll-id uint))
    (let ((poll-data (unwrap! (map-get? polls poll-id) (err ERR_POLL_NOT_FOUND))))
        (asserts! (get is-finalized poll-data) (err ERR_POLL_NOT_ENDED))
        (ok {
            question: (get question poll-data),
            options: (get options poll-data),
            total-votes: (get total-votes poll-data),
            tallies: (build-tallies-list poll-id (get options poll-data))
        })))

(define-private (build-tallies-list (poll-id uint) (options (list 10 (string-ascii 64))))
    (let ((indices (list u0 u1 u2 u3 u4 u5 u6 u7 u8 u9)))
        (map get-tally-for-option 
             (slice indices u0 (len options))
             (list poll-id poll-id poll-id poll-id poll-id poll-id poll-id poll-id poll-id poll-id))))

(define-private (get-tally-for-option (option-index uint) (poll-id uint))
    (default-to u0 (map-get? poll-tallies {poll-id: poll-id, option: option-index})))

(define-private (slice (lst (list 10 uint)) (start uint) (length uint))
    (if (is-eq length u0)
        (list)
        (if (is-eq length u1)
            (list (unwrap-panic (element-at lst start)))
            (if (is-eq length u2)
                (list (unwrap-panic (element-at lst start)) 
                      (unwrap-panic (element-at lst (+ start u1))))
                (if (is-eq length u3)
                    (list (unwrap-panic (element-at lst start)) 
                          (unwrap-panic (element-at lst (+ start u1)))
                          (unwrap-panic (element-at lst (+ start u2))))
                    (if (is-eq length u4)
                        (list (unwrap-panic (element-at lst start)) 
                              (unwrap-panic (element-at lst (+ start u1)))
                              (unwrap-panic (element-at lst (+ start u2)))
                              (unwrap-panic (element-at lst (+ start u3))))
                        (if (is-eq length u5)
                            (list (unwrap-panic (element-at lst start)) 
                                  (unwrap-panic (element-at lst (+ start u1)))
                                  (unwrap-panic (element-at lst (+ start u2)))
                                  (unwrap-panic (element-at lst (+ start u3)))
                                  (unwrap-panic (element-at lst (+ start u4))))
                            lst)))))))

(define-read-only (get-commitment (poll-id uint) (voter principal))
    (match (map-get? poll-votes {poll-id: poll-id, voter: voter})
        vote-data (some (get commitment vote-data))
        none))

(define-read-only (has-voted (poll-id uint) (voter principal))
    (is-some (map-get? poll-votes {poll-id: poll-id, voter: voter})))

(define-read-only (has-revealed (poll-id uint) (voter principal))
    (match (map-get? poll-votes {poll-id: poll-id, voter: voter})
        vote-data (get revealed vote-data)
        false))

(define-read-only (is-eligible-voter (poll-id uint) (voter principal))
    (default-to false (map-get? voter-eligibility {poll-id: poll-id, voter: voter})))

(define-read-only (get-poll-phase (poll-id uint))
    (let ((poll-data (unwrap! (map-get? polls poll-id) (err ERR_POLL_NOT_FOUND)))
          (current-height stacks-block-height))
        (if (<= current-height (get commit-end-height poll-data))
            (ok "commit")
            (if (<= current-height (get reveal-end-height poll-data))
                (ok "reveal")
                (if (get is-finalized poll-data)
                    (ok "finalized")
                    (ok "ended-not-finalized"))))))

(define-read-only (get-active-polls)
    (var-get poll-counter))

(define-private (is-poll-active (poll-id uint))
    (match (map-get? polls poll-id)
        poll-data (not (get is-finalized poll-data))
        false))

(define-public (emergency-stop (poll-id uint))
    (let ((poll-data (unwrap! (map-get? polls poll-id) (err ERR_POLL_NOT_FOUND))))
        (asserts! (is-eq tx-sender (var-get contract-owner)) (err ERR_NOT_AUTHORIZED))
        (map-set polls poll-id (merge poll-data {is-finalized: true}))
        (ok true)))

(define-public (transfer-ownership (new-owner principal))
    (begin
        (asserts! (is-eq tx-sender (var-get contract-owner)) (err ERR_NOT_AUTHORIZED))
        (var-set contract-owner new-owner)
        (ok true)))

(define-read-only (get-contract-owner)
    (var-get contract-owner))

(define-read-only (get-poll-count)
    (var-get poll-counter))

(define-read-only (get-vote-tally (poll-id uint) (option uint))
    (default-to u0 (map-get? poll-tallies {poll-id: poll-id, option: option})))

(define-read-only (get-delegation (poll-id uint) (delegator principal))
    (map-get? poll-delegations {poll-id: poll-id, delegator: delegator}))

(define-read-only (has-delegation (poll-id uint) (delegator principal))
    (is-some (map-get? poll-delegations {poll-id: poll-id, delegator: delegator})))

(define-public (submit-delegated-commitment (poll-id uint) (delegator principal) (commitment (buff 32)))
    (let ((poll-data (unwrap! (map-get? polls poll-id) (err ERR_POLL_NOT_FOUND)))
          (current-height stacks-block-height)
          (delegate (unwrap! (map-get? poll-delegations {poll-id: poll-id, delegator: delegator}) (err ERR_INVALID_DELEGATE))))
        (asserts! (is-eq delegate tx-sender) (err ERR_NOT_AUTHORIZED))
        (asserts! (default-to false (map-get? voter-eligibility {poll-id: poll-id, voter: delegator})) (err ERR_NOT_AUTHORIZED))
        (asserts! (<= current-height (get commit-end-height poll-data)) (err ERR_COMMIT_PERIOD_ENDED))
        (asserts! (is-none (map-get? poll-votes {poll-id: poll-id, voter: delegator})) (err ERR_ALREADY_VOTED))
        (map-set poll-votes {poll-id: poll-id, voter: delegator} {commitment: commitment, revealed: false, vote-option: u0, nonce: u0})
        (ok true)))

(define-public (reveal-delegated-vote (poll-id uint) (delegator principal) (vote-option uint) (nonce uint))
    (let ((poll-data (unwrap! (map-get? polls poll-id) (err ERR_POLL_NOT_FOUND)))
          (vote-data (unwrap! (map-get? poll-votes {poll-id: poll-id, voter: delegator}) (err ERR_INVALID_COMMIT)))
          (current-height stacks-block-height)
          (delegate (unwrap! (map-get? poll-delegations {poll-id: poll-id, delegator: delegator}) (err ERR_INVALID_DELEGATE)))
          (computed-commitment (compute-commitment vote-option nonce delegator)))
        (asserts! (is-eq delegate tx-sender) (err ERR_NOT_AUTHORIZED))
        (asserts! (> current-height (get commit-end-height poll-data)) (err ERR_NOT_IN_REVEAL_PHASE))
        (asserts! (<= current-height (get reveal-end-height poll-data)) (err ERR_REVEAL_PERIOD_ENDED))
        (asserts! (not (get revealed vote-data)) (err ERR_ALREADY_REVEALED))
        (asserts! (is-eq (get commitment vote-data) computed-commitment) (err ERR_INVALID_REVEAL))
        (asserts! (< vote-option (len (get options poll-data))) (err ERR_INVALID_REVEAL))
        (map-set poll-votes {poll-id: poll-id, voter: delegator} {commitment: (get commitment vote-data), revealed: true, vote-option: vote-option, nonce: nonce})
        (let ((current-tally (default-to u0 (map-get? poll-tallies {poll-id: poll-id, option: vote-option}))))
            (map-set poll-tallies {poll-id: poll-id, option: vote-option} (+ current-tally u1)))
        (map-set polls poll-id (merge poll-data {total-votes: (+ (get total-votes poll-data) u1)}))
        (ok true)))
