# Auth & Session Interface Contract (`/api/auth/*`)

- **Core Mapping**: `CampusSessionManager`, `HunauAuthGateway`, `CampusCookieJar`, `PortalIdentity`, `CimsLogin`
- **Upstream Hosts**:
  - `https://sso.hunau.edu.cn` (`/cas/login`, `/portal/main.html`, `/portal/user/fetchCurrentUserInfo`, `/portal/auth/casLogin`)
  - `https://portal.hunau.edu.cn` (`/login`, `/index`, `/fusion/workspace`)
  - `https://passport2.chaoxing.com` / `https://passport2-api.chaoxing.com` / `https://auth.chaoxing.com`
- **HTTPS Upgrade Rule**: Redirect `Location` headers with `http://` for `portal.hunau.edu.cn`, `passport2.chaoxing.com`, `passport2-api.chaoxing.com`, `bxpt.hunau.edu.cn`, `sun.hunau.edu.cn`, `fin-serv.hunau.edu.cn` MUST be upgraded to `https://`.

---

## Stateless Worker Session Model

For Cloudflare Workers:
1. `POST /api/auth/login` performs CAS + Portal + Chaoxing SSO login, serializes the resulting cookie jar (`CampusCookieJar` snapshot) + `PortalIdentity`, encrypts/signs it (e.g. AES-GCM), and returns it as a session token (`X-Client-Session` header / payload).
2. Authenticated endpoints read `X-Client-Session` (or `Authorization: Bearer <token>`), reconstruct cookies for the request, and emit a refreshed `X-Client-Session` if upstream sets new cookies.

---

## Endpoints

### 1. `POST /api/auth/login`
Authenticates with HUNAU CAS credentials.

**Request Body**
```ts
interface LoginRequest {
  oaId?: string;      // 学工号 (alias: username)
  username?: string;
  oaKey?: string;     // 密码 (alias: password)
  password?: string;
}
```

**Response (`200 OK`)**
```ts
interface LoginResponse {
  ok: true;
  message: string; // e.g. "登录成功"
  data: {
    student: {
      username: string;
      realName: string;
      userId?: string;
    };
  };
}
```

**Errors**: `400 missing_credentials` / `invalid_json`, `401 unauthorized` (`AuthException` — invalid credentials, captcha required, untrusted redirect).

---

### 2. `GET /api/auth/profile`
Verifies active session and returns current student identity.

**Response (`200 OK`)**
```ts
interface ProfileResponse {
  ok: true;
  data: {
    username: string;
    realName: string;
    userId?: string;
  };
}
```

**Errors**: `401 unauthorized` when session is missing or expired.

---

### 3. `POST /api/auth/logout`
Clears session cookies/state.

**Response (`200 OK`)**
```ts
interface LogoutResponse {
  ok: true;
  data: { loggedOut: true };
}
```

---

## Subsystem Token / Ticket Helpers (Internal to Server/Core)

- **YDJWXT OAuth Token** (`CampusSessionManager.getYdjwxtToken`): Exchanges Chaoxing OAuth2 code at `auth.chaoxing.com/connect/oauth2/authorize?...` -> `ydjwxt.hunau.edu.cn/njwhd/login/oauth2`, yielding a `token` valid ~12h.
- **Subsystem CAS Ticket Exchange** (`HunauAuthGateway.exchangeCasTicket`): Used for XGXT (`xgxt.hunau.edu.cn/cas`), Repairs (`bxpt.hunau.edu.cn/relax/sso/cas/login`), etc.
- **CIMS RSA Encryption** (`cims_login.dart`): Encrypts `password|token` with RSA PKCS#1 v1.5 for CIMS/CAS where required.
