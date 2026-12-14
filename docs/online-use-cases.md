# Online Features — Use Cases

**Status:** working reference for the current staging build. It describes what the
game does today, including known limitations. It does not replace the backend
contract in [`server/README.md`](../server/README.md).

The game is **local-first**. Local play, local saves and Credits work without a
network. Online features are enabled by default when the game is started with
`psdk.bat`; set `DUNGEON_CRITTERS_OFFLINE=1` to force local-only mode.
`psdk-online.bat` remains a compatible alias and the launcher used for
`--check`.

UI labels below are shown as **English / Español**.

---

## 1. Play

### PLAY-01 — Load a local save

**Actor:** player at the title screen.

**Preconditions**

- The game is running, online or offline.
- At least one local save file exists.

**Trigger:** Title → **Play / Jugar** → select a save → confirm.

**Main flow**

1. The game opens the local save selection.
2. The player selects an existing save.
3. PSDK loads the local save file from disk.
4. If cloud saves are configured, the game records which local file and
   content hash were loaded. This lets the next save know whether it is
   advancing the same local lineage.
5. The player continues in the map.

**Postconditions**

- The local save is the source of truth.
- No network request is required to load a local save.
- Online synchronization, if enabled, starts only after the player saves again.

**Alternative flows**

- **No local save:** the Play screen offers a new game instead.
- **Offline launch:** the save loads normally; cloud features are absent.
- **Cloud save exists but local save does not:** cloud history can be viewed from
  the title hub, but restoring writes a local file first.
- **Loaded a restored cloud save:** the game returns to the title and the player
  chooses Play again. A restart is not required.

**Related data**

- Local save files.
- If online: `CloudSaveRuntime` remembers the loaded file/hash for lineage.
- If online: the local slot number is derived from the save filename.

---

### PLAY-02 — Create a new local save

**Actor:** player at the title screen.

**Preconditions**

- The game is running.
- At least one local save slot is free, or the game allows overwriting.

**Trigger:** Title → **Play / Jugar** → new game / empty slot.

**Main flow**

1. The player starts a new game.
2. PSDK creates a new local save file.
3. If cloud saves are configured, the game clears the old loaded-game lineage and
   selects the new save as the active lineage.
4. The player saves the game locally.

**Postconditions**

- A new local save exists.
- Cloud binding is **not** created until the first successful cloud upload for
  that local slot.
- The first cloud upload binds that local slot to the current account.

**Alternative flows and limitations**

- A local slot that was already bound to an account cannot be uploaded to a
  different account. The client rejects it as:
  `local save slot is bound to another account`.
- The current UI has no “move this save to another account” command. To use a
  different account, create a new local save or add an explicit transfer flow.
- Local slot bindings are stored in:
  `%APPDATA%\Dungeon Critters\cloud-save-pending.json`
  under `bindings`.

**Binding example**

```json
{
  "bindings": {
    "1": "account-uuid",
    "2": "account-uuid"
  }
}
```

The key is the local save slot; the value is the account UUID.

---

## 2. Credits

### CRED-01 — View Credits

**Actor:** any player.

**Preconditions:** none.

**Trigger:** Title → **Credits / Créditos**.

**Main flow**

1. The game shows the Credits screen using the project’s book-style UI.
2. The player returns with Back / Cancel.

**Postconditions:** none. No account, network, save, or cloud request is involved.

**Notes**

- The Credits label comes from the project text catalogue, not PSDK’s hardcoded
  title text.
- Offline and online launches show the same Credits screen.

---

## 3. Cloud

### CLOUD-00 — Open “Account and cloud”

**Actor:** player at the title screen.

**Preconditions**

- Online features are configured for this launch, normally by starting with
  `psdk.bat` (the same command used by Pokémon Studio).

**Trigger:** Title → **Account and cloud / Cuenta y nube**.

**Main flow**

1. The game opens the cloud hub.
2. The hub shows available sections:
   - **Account / Cuenta** — login, registration, logout, verification resend,
     password recovery.
   - **Cloud history / Historial de nube** — only when cloud saves are
     configured and the player is authenticated.
   - **Public profile / Perfil público** — only when the API is available and
     the player is authenticated.
   - **Ranking / Clasificación** — when the ranking service is configured.
3. The hub shows a status line explaining the current account/cloud state.

**Postconditions**

- No account is created and no save is uploaded merely by opening the hub.
- Selecting Account opens the account screen.

**Alternative flows**

- **Not authenticated:** cloud history and profile are not offered; Account is
  still available.
- **Authenticated but unverified:** the hub explains that the email must be
  verified before cloud features are enabled.
- **Online not configured:** the game remains local-only; the hub explains that
  cloud features are unavailable.

---

### CLOUD-01 — Register an account

**Actor:** new player.

**Preconditions**

- Online features are configured.
- The player is not already logged in with a verified account.

**Trigger:** Title → **Account and cloud** → **Account** → switch to
**Register** with `F2` or `Y`.

**Main flow**

1. The account screen shows the registration mode.
2. The player enters an email address and presses Enter.
3. The player enters a password of at least 12 characters and presses Enter.
4. The password line changes to **Confirm password / Confirma la contraseña**.
5. The player enters the same password again and presses Enter.
6. The game validates:
   - email is non-empty,
   - password is at least 12 characters,
   - both passwords match.
7. The game sends `POST /v1/accounts` with email and password.
8. The server creates the account as **unverified** and sends a verification
   email through Mailjet.
9. The game returns to the login screen with the message:
   **“Check your email and verify your account…”**.

**Postconditions**

- The account exists in the server database but is not verified.
- A verification email has been requested.
- The player cannot use cloud saves or the public profile until verification is
  complete.
- No session is created by registration alone.

**Alternative flows**

| Condition | Result |
| --- | --- |
| Passwords differ | **“Passwords do not match.”**; nothing is sent. |
| Password shorter than 12 characters | Invalid registration message; nothing is sent. |
| Email already registered | Registration conflict message; the player may sign in or recover access. |
| Mailjet/API unavailable | Registration failure message; no verified account is claimed. |
| Rate limited | The account attempt is temporarily limited. |
| Service unavailable | The player is told to retry later. |

**Verification**

1. Open the verification email.
2. Open the link; it is served by the API and verifies the account.
3. Return to the game.
4. Sign in with the registered email and password.
5. The session is now verified and cloud features are available.

If the email does not arrive, the account screen offers **resend verification**
(`F3`). The resend flow requires the account email and password.

---

### CLOUD-02 — Log in

**Actor:** player with an existing account.

**Preconditions**

- Online features are configured.
- The account exists.
- The account has been verified for cloud features.

**Trigger:** Title → **Account and cloud** → **Account** → sign-in mode.

**Main flow**

1. The player enters email and password.
2. The player presses Enter.
3. The game sends `POST /v1/sessions`.
4. The server returns an access token and a refresh token.
5. The game stores the session using Windows DPAPI for the current Windows user.
6. The account screen switches to the logged-in state.

**Postconditions**

- The player is authenticated.
- The session survives game restarts for the same Windows user.
- Access tokens are refreshed automatically when needed.
- If the account is verified, cloud history, profile and cloud upload are
  available.
- Reopening the account screen shows **Account / Sign out** with
  `Enter: sign out | Esc: back`; the email/password fields are hidden in that
  state.

**Alternative flows**

| Condition | Result |
| --- | --- |
| Wrong password | Sign-in failure; no session installed. |
| Account unverified | A restricted session is created; the game prompts to resend verification. Cloud remains disabled. |
| Rate limited | Temporary sign-in limit message. |
| Service unavailable | Retry-later message. |
| Session storage unavailable | The player can play online in the current run, but the session cannot persist to the next restart. |
| Already authenticated | The account screen shows logout instead of the login form. |

**Session notes**

- The access and refresh tokens are not written into the repository or logs.
- The session is bound to the Windows user through DPAPI.
- On a different Windows profile, the player must sign in again.
- Logout revokes the current server session and clears the local session.

---

### CLOUD-03 — Resend verification email

**Actor:** player whose account is unverified or whose verification link was lost.

**Trigger:** Account screen → `F3`, or the unverified-session prompt.

**Main flow**

1. The player enters email and password.
2. The game sends `POST /v1/accounts/resend-verification`.
3. The server sends a new verification email if the request is valid.
4. The game shows a neutral “check your email” message.

**Postconditions**

- A new email may be sent.
- The game does not reveal whether the address exists.
- The account remains unverified until the link is opened.

**Errors:** rate limit, invalid credentials, or service unavailable.

---

### CLOUD-04 — Recover a password

**Actor:** player who cannot sign in.

**Trigger:** Account screen → `F4`.

**Main flow**

1. Enter the account email and submit.
2. The server sends a recovery email if the account exists.
3. Open the recovery link, copy the code.
4. Return to the account screen, paste the code, submit.
5. The server replaces the password and revokes old sessions.

**Postconditions**

- Old sessions are invalidated.
- The player signs in with the new password.

**Security note:** recovery responses are deliberately neutral so they do not
reveal whether an email is registered.

---

### CLOUD-05 — Save the game to the cloud

**Actor:** authenticated, verified player in-game.

**Preconditions**

- Cloud saves are configured.
- The account is verified.
- The local save slot is not resolved to a different account.

**Trigger:** normal in-game save, then the cloud synchronization queue.

**Main flow**

1. The player saves the game.
2. PSDK writes and confirms the local save first. The local save remains the
   source of truth.
3. The game queues the exact bytes of that local save.
4. The queue worker requests the player’s profile and checks the local
   slot/account binding.
5. The client sends `POST /v1/saves/{slot}/versions` with:
   - payload bytes,
   - SHA-256,
   - parent version,
   - game/PSDK/compatibility identifiers,
   - declared score (medals, species caught, play time),
   - a unique upload ID.
6. The server validates size, hash, compatibility and authentication.
7. The server stores the version and updates the best leaderboard entry.
8. The local slot state becomes **synced / sincronizado**.

**Postconditions**

- The cloud has a new accepted version.
- The local save is unchanged and remains playable offline.
- The slot history and leaderboard can reflect the upload.

**Alternative flows**

| Condition | Result |
| --- | --- |
| Local file cannot be confirmed | Cloud queue is not used; local save still succeeds. |
| Account not verified | Upload is rejected; cloud features remain unavailable. |
| Local slot bound to another account | `local save slot is bound to another account`; slot enters error state. |
| Compatibility ID mismatch | Upload is rejected as an incompatible build. |
| Remote head advanced | A conflict is recorded. The player can compare and choose the local branch. |
| Network failure | Upload remains pending and is retried; the local save is safe. |
| Pending queue corrupt | The game reports a queue error; local save still works. |

**Statuses shown in the cloud history**

- `local; cloud unconfirmed`
- `pending / pendiente`
- `synced / sincronizado`
- `conflict / conflicto`
- `error / error`

**Retry behavior**

- Pending uploads retry periodically.
- The account screen exposes a manual retry hint (`X`).
- A conflict requires a manual choice; it is not silently overwritten.

---

### CLOUD-06 — View cloud history and resolve a conflict

**Actor:** authenticated player.

**Trigger:** Pause menu → **Cloud saves / Partidas en nube**, or title hub →
Cloud history.

**Main flow**

1. The game requests the slot list for the current account and the history for
   the selected slot.
2. Only slots returned by `GET /v1/saves` for that account are offered by the
   slot selector; a local slot bound to another account is skipped.
3. Accepted versions are listed with date, status and parent version.
4. If the remote head is newer than the local pending upload, the slot becomes a
   conflict.
5. Open the comparison screen.
6. Review the local and remote metadata.
7. Choose the local branch to advance the remote history, or keep/restore the
   desired version.

**Postconditions**

- The conflict is either resolved or remains visible for later.
- No remote bytes are downloaded just to resolve a conflict.
- The local save is not replaced by viewing history.

**Limitations**

- Restore is **not** available from the pause menu; the pause menu displays a
  message directing the player to the title hub.
- A conflicted slot cannot be uploaded again until the conflict is resolved.

---

### CLOUD-07 — Restore a cloud save

**Actor:** authenticated player at the **title hub**.

**Preconditions**

- Cloud saves configured.
- Remote restore enabled for this launch
  (`DUNGEON_CRITTERS_STAGING_RESTORE=true`, only for the exact staging URL).
- An accepted compatible version exists.
- An empty local slot or a confirmed replacement target is available.

**Trigger:** Title → Account and cloud → Cloud history → select a version →
**A: restore**.

**Main flow**

1. The game checks the current account and the selected version.
2. A warning explains that the save is a Ruby `Marshal` payload and that loading
   it can execute code.
3. The player confirms.
4. The game downloads the version, verifies the hash and compatibility ID.
5. It backs up any existing target file with a suffix such as
   `.pre-cloud-restore-YYYYMMDDHHMMSS`.
6. It writes the restored save into the local slot.
7. It records the account binding and base version.
8. The player returns to the title and chooses **Play**; no game restart is
   required.

**Postconditions**

- The selected local slot contains the restored save.
- A backup of the replaced file is preserved.
- The cloud version is not deleted.
- The player can load the restored save from the title.

**Alternative flows**

- **Restore disabled by launch configuration:** the game explains and stays in
  the history screen.
- **No empty local slot:** restore cannot proceed.
- **Pending uploads for that slot:** resolve the queue first.
- **Account mismatch:** restore is rejected.
- **Compatibility mismatch:** the version is rejected.
- **Network/session failure:** the local save is not replaced.

---

### CLOUD-08 — Edit the public profile

**Actor:** authenticated, verified player.

**Trigger:** Pause menu → Public profile, or title hub → Public profile.

**Main flow**

1. The game loads the current public alias from `GET /v1/me/profile`.
2. The player types a new alias.
3. Submit with Enter / A.
4. The game sends `PATCH /v1/me/profile`.
5. The server validates:
   - 3–20 characters,
   - letters, digits, `_` and `-`,
   - uniqueness ignoring case,
   - no reserved names,
   - change cooldown (currently 30 days).
6. The alias is saved and shown on the public ranking.

**Alternative flows**

- **Alias taken:** choose another.
- **Alias change limited:** wait for the cooldown.
- **Email unverified:** profile editing is rejected.
- **Account/session expired:** sign in again.

**Privacy note:** the ranking exposes the public alias, not the account email or
user UUID.

---

### CLOUD-09 — View the ranking

**Actor:** any player, authenticated or not.

**Trigger:** Pause menu → **Ranking / Clasificación**, or title hub → Ranking.

**Main flow**

1. The game requests `GET /v1/leaderboard?include_party=1`.
2. The server returns paginated entries ordered by:
   - medals descending,
   - species caught descending,
   - play time descending (more time ranks higher),
   - accepted date ascending.
3. The game displays rows with public alias, medals, species caught, play time
   and the six party critter icons (two-frame animation, 16×16 display from the
   64×32 source sheets).
4. The player’s own row is marked when a verified session is present.
5. Left/right changes page; up/down moves through rows; `A` retries on error.

**Postconditions**

- No account data is modified.
- The response does not expose `user_id` or email.

**Current label**

The screen currently uses **“Casual ranking (declared; *: you)”**. “Declared”
means the client supplies the score and the server validates/stores it without
re-reading the save; it is not an anti-cheat score. The label can be renamed
without changing the API.

**Who appears**

Every user with a `leaderboard_entries` row. A player appears after a successful
cloud save upload that qualifies for the leaderboard. Merely registering or
loading a local save does not create a ranking entry.

**Party metadata**

The ranking shows only the presentation fields needed for the animated icons:

```json
[
  {"species_id": 25, "form": 0, "female": false, "shiny": false, "egg": false}
]
```

- maximum six members;
- no levels, stats, moves, items or nicknames are uploaded;
- the client resolves the asset, never a server path;
- older entries without party show no icons until their next accepted upload;
- clients that do not request `include_party=1` keep receiving the original
  seven-field response.


---

## 4. Cross-cutting behavior

### 4.1 Online configuration

- `psdk.bat` enables:
  - API URL,
  - CA bundle,
  - compatibility ID,
  - optional remote restore.
- `DUNGEON_CRITTERS_OFFLINE=1` disables those variables and forces local mode.
- `psdk-online.bat` is a compatible alias and provides `--check`.
- Local saves, Credits and offline play never depend on the online configuration.

### 4.2 Compatibility

Uploads and restores carry:

- game version,
- PSDK version,
- compatibility ID.

A version saved with a different compatibility ID is not restored by a build
that does not match it. The client shows an incompatible-build message rather
than silently loading it.

### 4.3 Local data locations

| Data | Location |
| --- | --- |
| Game saves | PSDK local save directory |
| Cloud queue and slot bindings | `%APPDATA%\Dungeon Critters\cloud-save-pending.json` |
| Account session | Windows DPAPI protected store for the current Windows user |
| Restore backups | Next to the replaced save, with `.pre-cloud-restore-*` suffix |

### 4.4 Error philosophy

- Local saving is confirmed before cloud work is attempted.
- Cloud failures do not roll back a successful local save.
- Authentication errors require a login or verification.
- Conflicts require an explicit player choice.
- The UI should never claim that an upload succeeded before the server accepted
  it.

### 4.5 Security and privacy

- The server stores opaque save bytes and never deserializes `Marshal`.
- Restoring a remote `Marshal` save is explicitly warned about and remains
  opt-in for staging.
- Passwords and tokens are never written to the repository.
- The public ranking exposes aliases and scores, not emails or user UUIDs.
- The account screen masks passwords; password confirmation is required during
  registration.

---

## 5. Known limitations and next work

1. **Party display on the ranking:** implemented for uploads made after the
   migration; rows without party metadata show no icons until the player saves
   again.
2. **Local-save account transfer:** a local slot bound to one account cannot be
   rebound through the UI. Current options are a new save or using the original
   account. An explicit transfer flow should be designed and confirmed.
3. **“Casual ranking” label:** current UI wording; can be renamed to a global
   ranking label without changing the API.
4. **Cloud restore is staging-only:** production distribution needs a separate,
   reviewed configuration and security decision.
5. **Render Free cold starts:** first online request after inactivity can take
   tens of seconds; the UI shows pending status rather than success.
6. **Screen-level visual verification:** the full graphical flow still needs
   end-to-end checks in the real game client.

---

## 6. Minimal acceptance checklist

- [ ] Load an existing local save offline.
- [ ] Create a new local save offline.
- [ ] Open Credits.
- [ ] Register with mismatched passwords; confirm no request is sent.
- [ ] Register with matching passwords; receive the verification email.
- [ ] Verify the account and sign in.
- [ ] Relaunch the game and confirm the session persists.
- [ ] Save and confirm the local save exists.
- [ ] Upload a cloud save and see `synced`.
- [ ] View cloud history.
- [ ] Resolve a conflict without downloading remote bytes.
- [ ] Restore from the title hub and verify the backup file.
- [ ] Edit a public alias and see it on the ranking.
- [ ] Upload a save with a party; confirm the ranking shows six animated icons.
- [ ] Confirm more play time ranks above less play time when the other metrics
      are equal.
- [ ] Open the ranking unauthenticated; confirm no email/UUID is exposed.
- [ ] Log out and confirm cloud features require login again.

## 7. Implementation plans

- [Startup, authentication and unified save slots](plan-arranque-y-slots-unificados.md)
- [Party in the ranking and leaderboard ordering](plan-ranking-party-y-orden.md)

