;; file-registry
;; Decentralized cloud storage file registry contract
;; Manages file metadata, storage tracking, and access control

;; Error constants
(define-constant ERR-NOT-AUTHORIZED (err u501))
(define-constant ERR-FILE-NOT-FOUND (err u502))
(define-constant ERR-FILE-ALREADY-EXISTS (err u503))
(define-constant ERR-INVALID-PARAMETERS (err u504))
(define-constant ERR-ACCESS-DENIED (err u505))
(define-constant ERR-STORAGE-FAILED (err u506))
(define-constant ERR-PROVIDER-NOT-FOUND (err u507))
(define-constant ERR-INSUFFICIENT-PAYMENT (err u508))
(define-constant ERR-VERIFICATION-FAILED (err u509))
(define-constant ERR-DELETE-FAILED (err u510))

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant MAX-FILE-SIZE u1000000000) ;; 1GB max file size
(define-constant MIN-REPLICAS u2) ;; Minimum number of replicas
(define-constant MAX-FILENAME-LENGTH u256)
(define-constant VERIFICATION-REWARD u1000) ;; Reward for successful verification

;; Storage network contract reference
(define-constant STORAGE-NETWORK-CONTRACT .storage-network)

;; Data variables
(define-data-var total-files uint u0)
(define-data-var total-storage-used uint u0)
(define-data-var next-file-id uint u1)
(define-data-var verification-pool uint u0)

;; File metadata structure
(define-map files
  uint ;; file-id
  {
    owner: principal,
    filename: (string-ascii 256),
    file-hash: (buff 32),
    file-size: uint,
    upload-timestamp: uint,
    last-access: uint,
    is-public: bool,
    is-encrypted: bool,
    content-type: (string-ascii 64),
    replica-count: uint,
    status: (string-ascii 16) ;; "active", "archived", "deleted"
  }
)

;; File storage locations (which providers store which files)
(define-map file-storage
  { file-id: uint, provider: principal }
  {
    storage-timestamp: uint,
    last-verification: uint,
    verification-count: uint,
    is-verified: bool,
    chunk-hash: (buff 32)
  }
)

;; File access permissions
(define-map file-permissions
  { file-id: uint, user: principal }
  {
    can-read: bool,
    can-write: bool,
    can-delete: bool,
    granted-by: principal,
    granted-at: uint
  }
)

;; User file ownership tracking
(define-map user-files
  principal
  (list 1000 uint) ;; List of file IDs owned by user
)

;; File sharing links (for public access)
(define-map sharing-links
  (buff 32) ;; link-hash
  {
    file-id: uint,
    created-by: principal,
    expires-at: uint,
    access-count: uint,
    max-access: uint
  }
)

;; Storage provider file index
(define-map provider-files
  principal
  (list 1000 uint) ;; List of file IDs stored by provider
)

;; File upload and storage function
(define-public (store-file 
    (filename (string-ascii 256)) 
    (file-hash (buff 32)) 
    (file-size uint) 
    (content-type (string-ascii 64))
    (is-public bool)
    (is-encrypted bool)
    (providers (list 5 principal)))
  (let
    (
      (sender tx-sender)
      (current-time burn-block-height)
      (file-id (var-get next-file-id))
      (replica-count (len providers))
    )
    ;; Validate parameters
    (asserts! (> file-size u0) ERR-INVALID-PARAMETERS)
    (asserts! (<= file-size MAX-FILE-SIZE) ERR-INVALID-PARAMETERS)
    (asserts! (>= replica-count MIN-REPLICAS) ERR-INVALID-PARAMETERS)
    (asserts! (<= (len filename) MAX-FILENAME-LENGTH) ERR-INVALID-PARAMETERS)
    
    ;; Ensure file doesn't already exist
    (asserts! (is-none (index-of (default-to (list) (map-get? user-files sender)) file-id)) ERR-FILE-ALREADY-EXISTS)
    
    ;; Allocate storage with providers
    (unwrap! (allocate-storage-with-providers providers file-size) ERR-STORAGE-FAILED)
    
    ;; Create file metadata
    (map-set files file-id
      {
        owner: sender,
        filename: filename,
        file-hash: file-hash,
        file-size: file-size,
        upload-timestamp: current-time,
        last-access: current-time,
        is-public: is-public,
        is-encrypted: is-encrypted,
        content-type: content-type,
        replica-count: replica-count,
        status: "active"
      }
    )
    
    ;; Record storage locations
    (unwrap! (record-storage-locations file-id providers) ERR-STORAGE-FAILED)
    
    ;; Update user file list
    (update-user-files sender file-id)
    
    ;; Update statistics
    (var-set total-files (+ (var-get total-files) u1))
    (var-set total-storage-used (+ (var-get total-storage-used) file-size))
    (var-set next-file-id (+ file-id u1))
    
    (ok file-id)
  )
)

;; Retrieve file metadata and storage information
(define-public (retrieve-file (file-id uint))
  (let
    (
      (sender tx-sender)
      (file-data (unwrap! (map-get? files file-id) ERR-FILE-NOT-FOUND))
      (file-owner (get owner file-data))
    )
    ;; Check access permissions
    (asserts! (or 
      (is-eq sender file-owner)
      (get is-public file-data)
      (has-read-permission file-id sender)
    ) ERR-ACCESS-DENIED)
    
    ;; Update last access time
    (map-set files file-id
      (merge file-data { last-access: burn-block-height })
    )
    
    (ok file-data)
  )
)

;; Delete file from network
(define-public (delete-file (file-id uint))
  (let
    (
      (sender tx-sender)
      (file-data (unwrap! (map-get? files file-id) ERR-FILE-NOT-FOUND))
      (file-owner (get owner file-data))
      (file-size (get file-size file-data))
    )
    ;; Check deletion permissions
    (asserts! (or
      (is-eq sender file-owner)
      (has-delete-permission file-id sender)
    ) ERR-ACCESS-DENIED)
    
    ;; Release storage from all providers
    (unwrap! (release-storage-from-providers file-id file-size) ERR-DELETE-FAILED)
    
    ;; Mark file as deleted
    (map-set files file-id
      (merge file-data { status: "deleted" })
    )
    
    ;; Update statistics
    (var-set total-storage-used (if (>= (var-get total-storage-used) file-size)
                                   (- (var-get total-storage-used) file-size)
                                   u0))
    
    (ok true)
  )
)

;; Update file access permissions
(define-public (update-access (file-id uint) (user principal) (can-read bool) (can-write bool) (can-delete bool))
  (let
    (
      (sender tx-sender)
      (file-data (unwrap! (map-get? files file-id) ERR-FILE-NOT-FOUND))
      (file-owner (get owner file-data))
      (current-time burn-block-height)
    )
    ;; Only file owner can update permissions
    (asserts! (is-eq sender file-owner) ERR-NOT-AUTHORIZED)
    
    ;; Set permissions
    (map-set file-permissions { file-id: file-id, user: user }
      {
        can-read: can-read,
        can-write: can-write,
        can-delete: can-delete,
        granted-by: sender,
        granted-at: current-time
      }
    )
    
    (ok true)
  )
)

;; Verify file storage with provider
(define-public (verify-storage (file-id uint) (provider principal) (verification-hash (buff 32)))
  (let
    (
      (sender tx-sender)
      (file-data (unwrap! (map-get? files file-id) ERR-FILE-NOT-FOUND))
      (storage-data (unwrap! (map-get? file-storage { file-id: file-id, provider: provider }) ERR-PROVIDER-NOT-FOUND))
      (expected-hash (get file-hash file-data))
      (current-time burn-block-height)
    )
    ;; Verify hash matches
    (asserts! (is-eq verification-hash expected-hash) ERR-VERIFICATION-FAILED)
    
    ;; Update storage verification data
    (map-set file-storage { file-id: file-id, provider: provider }
      (merge storage-data
        {
          last-verification: current-time,
          verification-count: (+ (get verification-count storage-data) u1),
          is-verified: true
        }
      )
    )
    
    ;; Reward verifier if verification pool has funds
    (if (>= (var-get verification-pool) VERIFICATION-REWARD)
      (begin
        (try! (stx-transfer? VERIFICATION-REWARD (as-contract tx-sender) sender))
        (var-set verification-pool (- (var-get verification-pool) VERIFICATION-REWARD))
      )
      false
    )
    
    (ok true)
  )
)

;; Create shareable link for file
(define-public (create-sharing-link (file-id uint) (expires-in-blocks uint) (max-access uint))
  (let
    (
      (sender tx-sender)
      (file-data (unwrap! (map-get? files file-id) ERR-FILE-NOT-FOUND))
      (file-owner (get owner file-data))
      (current-block burn-block-height)
      (link-hash (sha256 (concat (unwrap! (to-consensus-buff? file-id) (err u0)) 
                                (unwrap! (to-consensus-buff? current-block) (err u0)))))
    )
    ;; Only file owner can create sharing links
    (asserts! (is-eq sender file-owner) ERR-NOT-AUTHORIZED)
    
    ;; Create sharing link
    (map-set sharing-links link-hash
      {
        file-id: file-id,
        created-by: sender,
        expires-at: (+ current-block expires-in-blocks),
        access-count: u0,
        max-access: max-access
      }
    )
    
    (ok link-hash)
  )
)

;; Private helper functions
(define-private (allocate-storage-with-providers (providers (list 5 principal)) (size uint))
  (let ((size-per-provider (if (> (len providers) u0) (/ size (len providers)) u0)))
    ;; Iterate through providers and allocate storage
    (fold allocate-to-provider providers { size: size-per-provider, success: (ok true) })
    (ok true)
  )
)

(define-private (allocate-to-provider (provider principal) (data { size: uint, success: (response bool uint) }))
  (if (is-ok (get success data))
    (begin
      ;; For now, simplified - in full implementation would use:
      ;; (try! (contract-call? STORAGE-NETWORK-CONTRACT allocate-storage provider (get size data)))
      data
    )
    data
  )
)

(define-private (record-storage-locations (file-id uint) (providers (list 5 principal)))
  (begin
    ;; Record storage location for each provider
    (fold record-storage-for-provider providers file-id)
    (ok true)
  )
)

(define-private (record-storage-for-provider (provider principal) (file-id uint))
  (begin
    (map-set file-storage { file-id: file-id, provider: provider }
      {
        storage-timestamp: burn-block-height,
        last-verification: u0,
        verification-count: u0,
        is-verified: false,
        chunk-hash: 0x00000000000000000000000000000000000000000000000000000000000000
      }
    )
    ;; Update provider file list
    (update-provider-files provider file-id)
    file-id
  )
)

(define-private (release-storage-from-providers (file-id uint) (size uint))
  ;; Simplified implementation - in practice would iterate through providers
  ;; and call contract-call? for each provider to release storage
  (ok true)
)


(define-private (update-provider-files (provider principal) (file-id uint))
  (begin
    (map-set provider-files provider 
      (match (as-max-len? (append (default-to (list) (map-get? provider-files provider)) file-id) u1000)
        success success
        (default-to (list) (map-get? provider-files provider))
      )
    )
    true
  )
)

(define-private (get-file-providers (file-id uint))
  ;; Simplified - returns empty list for now
  ;; In full implementation, would maintain a reverse index or scan storage maps
  ;; For demo purposes, returning a hardcoded list
  (list)
)

(define-private (update-user-files (user principal) (file-id uint))
  (begin
    (map-set user-files user 
      (match (as-max-len? (append (default-to (list) (map-get? user-files user)) file-id) u1000)
        success success
        (default-to (list) (map-get? user-files user))
      )
    )
    true
  )
)

(define-private (has-read-permission (file-id uint) (user principal))
  (default-to false 
    (get can-read (map-get? file-permissions { file-id: file-id, user: user }))
  )
)

(define-private (has-delete-permission (file-id uint) (user principal))
  (default-to false 
    (get can-delete (map-get? file-permissions { file-id: file-id, user: user }))
  )
)

;; Read-only functions
(define-read-only (get-file-info (file-id uint))
  (map-get? files file-id)
)

(define-read-only (get-file-storage-info (file-id uint) (provider principal))
  (map-get? file-storage { file-id: file-id, provider: provider })
)

(define-read-only (get-user-files (user principal))
  (map-get? user-files user)
)

(define-read-only (get-file-permissions (file-id uint) (user principal))
  (map-get? file-permissions { file-id: file-id, user: user })
)

(define-read-only (get-sharing-link-info (link-hash (buff 32)))
  (map-get? sharing-links link-hash)
)

(define-read-only (get-registry-stats)
  {
    total-files: (var-get total-files),
    total-storage-used: (var-get total-storage-used),
    next-file-id: (var-get next-file-id),
    verification-pool: (var-get verification-pool)
  }
)

(define-read-only (get-provider-files (provider principal))
  (map-get? provider-files provider)
)

(define-read-only (can-access-file (file-id uint) (user principal))
  (match (map-get? files file-id)
    file-data 
      (or 
        (is-eq user (get owner file-data))
        (get is-public file-data)
        (has-read-permission file-id user)
      )
    false
  )
)
