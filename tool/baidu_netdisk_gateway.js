const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type",
  "Cache-Control": "no-store",
};

const BAIDU_TOKEN_URL = "https://openapi.baidu.com/oauth/2.0/token";
const GITHUB_AUTHORIZE_URL = "https://github.com/login/oauth/authorize";
const GITHUB_TOKEN_URL = "https://github.com/login/oauth/access_token";
const DEFAULT_GITHUB_APP_REDIRECT_URI = "likecheng://oauth/github";

function jsonResponse(data, status = 200, extraHeaders = {}) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      ...CORS_HEADERS,
      ...extraHeaders,
      "Content-Type": "application/json; charset=utf-8",
    },
  });
}

function htmlResponse(html, status = 200) {
  return new Response(html, {
    status,
    headers: {
      ...CORS_HEADERS,
      "Content-Type": "text/html; charset=utf-8",
      "Referrer-Policy": "no-referrer",
      "X-Robots-Tag": "noindex, nofollow",
      "Permissions-Policy": "camera=(), microphone=(), geolocation=()",
      "Content-Security-Policy":
        "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
      "X-Content-Type-Options": "nosniff",
    },
  });
}

function escapeHtml(value) {
  return String(value)
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;")
    .replaceAll("'", "&#39;");
}

function renderOAuthCallbackHtml({
  title,
  code,
  state,
  appRedirectUri,
}) {
  const query = new URLSearchParams({ code });
  if (state) query.set("state", state);
  return renderAppCallbackHtml({
    title,
    message: "授权已经完成，正在返回梨课程。",
    query,
    appRedirectUri,
  });
}

function appDeepLink(appRedirectUri, query) {
  const separator = appRedirectUri.includes("?") ? "&" : "?";
  return `${appRedirectUri}${separator}${query.toString()}`;
}

function renderAppPageHtml({
  title,
  heading,
  message,
  detail = "",
  primaryHref = "",
  primaryText = "",
  autoRedirectMs = 0,
  showProgress = false,
}) {
  const redirectScript =
    autoRedirectMs > 0 && primaryHref
      ? `<script>setTimeout(() => { window.location.href = ${JSON.stringify(
          primaryHref
        )}; }, ${autoRedirectMs});</script>`
      : "";
  const progress = showProgress
    ? '<div class="progress" aria-hidden="true"><span></span></div>'
    : "";
  const action = primaryHref
    ? `<a class="action" href="${escapeHtml(primaryHref)}">${escapeHtml(
        primaryText
      )}</a>`
    : "";
  return `<!DOCTYPE html>
<html lang="zh-CN">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <meta name="color-scheme" content="light dark">
  <meta name="theme-color" content="#f6f3fb" media="(prefers-color-scheme: light)">
  <meta name="theme-color" content="#211d2d" media="(prefers-color-scheme: dark)">
  <title>${escapeHtml(title)} - 梨课程</title>
  <style>
    :root {
      color-scheme: light dark;
      --bg: #f6f3fb;
      --text: #272136;
      --secondary: #716987;
      --brand: #6650a4;
      --brand-strong: #52407f;
      --line: #ded7ea;
      --soft: #ebe5f5;
    }
    @media (prefers-color-scheme: dark) {
      :root {
        --bg: #211d2d;
        --text: #f5f1fb;
        --secondary: #c9c1da;
        --brand: #b8a7ef;
        --brand-strong: #d0c3f8;
        --line: #433b58;
        --soft: #302a42;
      }
    }
    * { box-sizing: border-box; }
    html, body { min-height: 100%; }
    body {
      margin: 0;
      background: var(--bg);
      color: var(--text);
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", "PingFang SC",
        "Microsoft YaHei", sans-serif;
    }
    main {
      width: min(100%, 460px);
      min-height: 100svh;
      margin: 0 auto;
      padding:
        max(28px, env(safe-area-inset-top))
        24px
        max(28px, env(safe-area-inset-bottom));
      display: flex;
      flex-direction: column;
    }
    header {
      display: flex;
      align-items: center;
      justify-content: space-between;
      color: var(--brand);
      font-size: 13px;
      font-weight: 700;
    }
    .channel { color: var(--secondary); font-weight: 600; }
    section { margin: auto 0; padding: 48px 0; }
    .eyebrow {
      margin: 0 0 10px;
      color: var(--brand);
      font-size: 13px;
      font-weight: 700;
    }
    h1 {
      margin: 0;
      font-size: clamp(28px, 8vw, 36px);
      line-height: 1.18;
      letter-spacing: 0;
    }
    .message {
      margin: 14px 0 0;
      color: var(--secondary);
      font-size: 15px;
      line-height: 1.65;
      overflow-wrap: anywhere;
    }
    .detail {
      margin: 8px 0 0;
      color: var(--secondary);
      font-size: 12px;
      line-height: 1.55;
    }
    .progress {
      width: 100%;
      height: 3px;
      margin-top: 28px;
      overflow: hidden;
      background: var(--soft);
      border-radius: 3px;
    }
    .progress span {
      display: block;
      width: 38%;
      height: 100%;
      background: var(--brand);
      border-radius: inherit;
      animation: move 1.25s ease-in-out infinite;
    }
    .action {
      min-height: 46px;
      margin-top: 28px;
      padding: 13px 20px;
      display: flex;
      align-items: center;
      justify-content: center;
      background: var(--brand-strong);
      color: #fff;
      border-radius: 10px;
      text-decoration: none;
      font-size: 15px;
      font-weight: 700;
    }
    .action:focus-visible {
      outline: 3px solid var(--brand);
      outline-offset: 3px;
    }
    footer {
      border-top: 1px solid var(--line);
      padding-top: 16px;
      color: var(--secondary);
      font-size: 11px;
      line-height: 1.55;
    }
    @keyframes move {
      from { transform: translateX(-110%); }
      to { transform: translateX(360%); }
    }
    @media (prefers-reduced-motion: reduce) {
      .progress span { animation: none; width: 100%; }
    }
  </style>
</head>
<body>
  <main>
    <header><span>梨课程</span><span class="channel">GitHub</span></header>
    <section aria-live="polite">
      <p class="eyebrow">${escapeHtml(title)}</p>
      <h1>${escapeHtml(heading)}</h1>
      <p class="message">${escapeHtml(message)}</p>
      ${detail ? `<p class="detail">${escapeHtml(detail)}</p>` : ""}
      ${progress}
      ${action}
      <noscript><p class="detail">如果没有自动跳转，请点击上方按钮。</p></noscript>
    </section>
    <footer>此页面只用于完成梨课程授权，不保存课程、备份或账号密码。</footer>
  </main>
  ${redirectScript}
</body>
</html>`;
}

function renderAppCallbackHtml({
  title,
  message,
  query,
  appRedirectUri,
}) {
  const deepLink = appDeepLink(appRedirectUri, query);
  return renderAppPageHtml({
    title,
    heading: "正在返回梨课程",
    message,
    primaryHref: deepLink,
    primaryText: "返回梨课程",
    autoRedirectMs: 800,
    showProgress: true,
  });
}

function renderCallbackErrorHtml(
  message,
  {
    appRedirectUri = DEFAULT_GITHUB_APP_REDIRECT_URI,
    errorCode = "oauth_failed",
    detail = "",
  } = {}
) {
  const query = new URLSearchParams({ error: errorCode });
  const deepLink = appDeepLink(appRedirectUri, query);
  return renderAppPageHtml({
    title: "GitHub",
    heading: "授权没有完成",
    message,
    detail,
    primaryHref: deepLink,
    primaryText: "返回梨课程",
  });
}

function renderStatusHtml() {
  return renderAppPageHtml({
    title: "服务状态",
    heading: "梨课程服务正常",
    message: "授权服务可用。请从梨课程内发起网盘或 GitHub 连接。",
  });
}

function baiduConfigured(env) {
  return Boolean(
    env.BAIDU_CLIENT_ID &&
      env.BAIDU_CLIENT_SECRET &&
      env.BAIDU_REDIRECT_URI &&
      env.BAIDU_APP_NAME
  );
}

function githubConfigured(env) {
  return Boolean(
    env.GITHUB_CLIENT_ID &&
      env.GITHUB_CLIENT_SECRET &&
      validHttpsUrl(env.GITHUB_REDIRECT_URI) &&
      validAppRedirectUri(env.GITHUB_APP_REDIRECT_URI)
  );
}

function githubRedirectUri(env) {
  return (env.GITHUB_REDIRECT_URI || "").trim();
}

function githubAppRedirectUri(env) {
  return (env.GITHUB_APP_REDIRECT_URI || DEFAULT_GITHUB_APP_REDIRECT_URI).trim();
}

function githubInstallUrl(env) {
  const slug = (env.GITHUB_APP_SLUG || "").trim();
  if (!/^[A-Za-z0-9-]+$/.test(slug)) return "";
  return `https://github.com/apps/${slug}/installations/new`;
}

function validState(value) {
  return typeof value === "string" && /^[A-Za-z0-9._~-]{16,256}$/.test(value);
}

function validCodeChallenge(value) {
  return typeof value === "string" && /^[A-Za-z0-9_-]{43,128}$/.test(value);
}

function validCodeVerifier(value) {
  return typeof value === "string" && /^[A-Za-z0-9._~-]{43,128}$/.test(value);
}

function validHttpsUrl(value) {
  try {
    return new URL(value).protocol === "https:";
  } catch {
    return false;
  }
}

function validAppRedirectUri(value) {
  const raw = (value || DEFAULT_GITHUB_APP_REDIRECT_URI).trim();
  try {
    const uri = new URL(raw);
    return uri.protocol === "likecheng:" && uri.hostname === "oauth";
  } catch {
    return false;
  }
}

function normalizeError(value, fallback) {
  const text = typeof value === "string" ? value.trim() : "";
  return text || fallback;
}

function baiduAuthorizationUrl(requestUrl, env) {
  const state = requestUrl.searchParams.get("state") || "";
  const authorize = new URL("https://openapi.baidu.com/oauth/2.0/authorize");
  authorize.searchParams.set("response_type", "code");
  authorize.searchParams.set("client_id", env.BAIDU_CLIENT_ID);
  authorize.searchParams.set("redirect_uri", env.BAIDU_REDIRECT_URI);
  authorize.searchParams.set("scope", "basic,netdisk");
  authorize.searchParams.set("display", "mobile");
  if (state) authorize.searchParams.set("state", state);
  return authorize.toString();
}

function githubAuthorizationUrl(requestUrl, env) {
  const state = requestUrl.searchParams.get("state") || "";
  const codeChallenge =
    requestUrl.searchParams.get("code_challenge") || "";
  if (!validState(state)) {
    throw new Error("Invalid or missing state");
  }
  if (!validCodeChallenge(codeChallenge)) {
    throw new Error("Invalid or missing code_challenge");
  }
  const authorize = new URL(GITHUB_AUTHORIZE_URL);
  authorize.searchParams.set("client_id", env.GITHUB_CLIENT_ID);
  authorize.searchParams.set("redirect_uri", githubRedirectUri(env));
  authorize.searchParams.set("state", state);
  authorize.searchParams.set("scope", "offline_access");
  authorize.searchParams.set("code_challenge", codeChallenge);
  authorize.searchParams.set("code_challenge_method", "S256");
  authorize.searchParams.set("prompt", "select_account");
  return authorize.toString();
}

async function fetchJson(url, options, timeoutMessage) {
  const controller = new AbortController();
  const timeoutId = setTimeout(() => controller.abort(), 8000);
  try {
    const response = await fetch(url, {
      ...options,
      signal: controller.signal,
    });
    const text = await response.text();
    let data;
    try {
      data = text ? JSON.parse(text) : {};
    } catch {
      throw new Error("OAuth provider returned invalid JSON");
    }
    return { response, data };
  } catch (error) {
    if (error?.name === "AbortError") {
      throw new Error(timeoutMessage);
    }
    throw error;
  } finally {
    clearTimeout(timeoutId);
  }
}

async function exchangeBaiduToken(body, env) {
  const {
    code,
    grant_type = "authorization_code",
    refresh_token,
  } = body;
  const params = new URLSearchParams();
  params.set("client_id", env.BAIDU_CLIENT_ID);
  params.set("client_secret", env.BAIDU_CLIENT_SECRET);

  if (grant_type === "refresh_token") {
    if (!refresh_token) {
      return jsonResponse(
        { success: false, error: "Missing refresh_token" },
        400
      );
    }
    params.set("grant_type", "refresh_token");
    params.set("refresh_token", refresh_token);
  } else if (grant_type === "authorization_code") {
    if (!code) {
      return jsonResponse(
        { success: false, error: "Missing authorization code" },
        400
      );
    }
    params.set("grant_type", "authorization_code");
    params.set("code", code);
    params.set("redirect_uri", env.BAIDU_REDIRECT_URI);
  } else {
    return jsonResponse(
      { success: false, error: "Unsupported grant_type" },
      400
    );
  }

  try {
    const { response, data } = await fetchJson(
      BAIDU_TOKEN_URL,
      {
        method: "POST",
        headers: { "Content-Type": "application/x-www-form-urlencoded" },
        body: params.toString(),
      },
      "Baidu API request timeout"
    );
    if (!response.ok || data.error) {
      return jsonResponse(
        {
          success: false,
          error:
            data.error_description ||
            data.error ||
            "Baidu OAuth failed",
        },
        400
      );
    }
    return jsonResponse({
      success: true,
      access_token: data.access_token,
      refresh_token: data.refresh_token,
      expires_in: data.expires_in,
      scope: data.scope || "",
    });
  } catch (error) {
    return jsonResponse(
      { success: false, error: String(error?.message || error) },
      502
    );
  }
}

async function exchangeGithubToken(body, env) {
  const {
    code,
    grant_type = "authorization_code",
    refresh_token,
    code_verifier,
  } = body;
  if (!githubConfigured(env)) {
    return jsonResponse(
      { success: false, error: "GitHub server configuration missing" },
      500
    );
  }
  const params = new URLSearchParams();
  params.set("client_id", env.GITHUB_CLIENT_ID);
  params.set("client_secret", env.GITHUB_CLIENT_SECRET);

  if (grant_type === "refresh_token") {
    if (!refresh_token) {
      return jsonResponse(
        { success: false, error: "Missing refresh_token" },
        400
      );
    }
    params.set("grant_type", "refresh_token");
    params.set("refresh_token", refresh_token);
  } else if (grant_type === "authorization_code") {
    if (!code) {
      return jsonResponse(
        { success: false, error: "Missing authorization code" },
        400
      );
    }
    if (!validCodeVerifier(code_verifier)) {
      return jsonResponse(
        { success: false, error: "Invalid or missing code_verifier" },
        400
      );
    }
    params.set("grant_type", "authorization_code");
    params.set("code", code);
    params.set("code_verifier", code_verifier);
    params.set("redirect_uri", env.GITHUB_REDIRECT_URI || "");
  } else {
    return jsonResponse(
      { success: false, error: "Unsupported grant_type" },
      400
    );
  }

  try {
    const { response, data } = await fetchJson(
      GITHUB_TOKEN_URL,
      {
        method: "POST",
        headers: {
          Accept: "application/json",
          "Content-Type": "application/x-www-form-urlencoded",
          "User-Agent": "LiKeCheng-OAuth-Gateway",
        },
        body: params.toString(),
      },
      "GitHub API request timeout"
    );
    if (!response.ok || data.error) {
      return jsonResponse(
        {
          success: false,
          error: normalizeError(
            data.error_description || data.error,
            "GitHub OAuth failed"
          ),
        },
        400
      );
    }
    return jsonResponse({
      success: true,
      access_token: data.access_token,
      refresh_token: data.refresh_token,
      expires_in: data.expires_in,
      refresh_token_expires_in: data.refresh_token_expires_in,
      token_type: data.token_type,
      scope: data.scope || "",
    });
  } catch (error) {
    return jsonResponse(
      { success: false, error: String(error?.message || error) },
      502
    );
  }
}

export default {
  async fetch(request, env) {
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }

    const requestUrl = new URL(request.url);
    const path = requestUrl.pathname.replace(/\/+$/, "") || "/";

    if (request.method === "GET") {
      if (path === "/github/authorize") {
        if (!githubConfigured(env)) {
          return htmlResponse(
            renderCallbackErrorHtml(
              "GitHub 授权服务暂时不可用，请稍后重试。",
              {
                appRedirectUri: githubAppRedirectUri(env),
                errorCode: "service_unavailable",
              }
            ),
            500
          );
        }
        try {
          return Response.redirect(githubAuthorizationUrl(requestUrl, env), 302);
        } catch (error) {
          return htmlResponse(
            renderCallbackErrorHtml(
              "授权请求不完整，请返回梨课程重新连接。",
              {
                appRedirectUri: githubAppRedirectUri(env),
                errorCode: "invalid_request",
                detail: String(error?.message || error),
              }
            ),
            400
          );
        }
      }

      if (path === "/github/callback") {
        if (!githubConfigured(env)) {
          return htmlResponse(
            renderCallbackErrorHtml(
              "GitHub 授权服务暂时不可用，请稍后重试。",
              {
                appRedirectUri: githubAppRedirectUri(env),
                errorCode: "service_unavailable",
              }
            ),
            500
          );
        }
        const error = requestUrl.searchParams.get("error");
        if (error) {
          return htmlResponse(
            renderCallbackErrorHtml(
              error === "access_denied"
                ? "你已取消 GitHub 授权。"
                : "GitHub 没有完成这次授权，请返回梨课程后重试。",
              {
                appRedirectUri: githubAppRedirectUri(env),
                errorCode: error === "access_denied"
                  ? "access_denied"
                  : "oauth_failed",
                detail: normalizeError(
                  requestUrl.searchParams.get("error_description"),
                  ""
                ),
              }
            ),
            400
          );
        }
        const code = requestUrl.searchParams.get("code") || "";
        const state = requestUrl.searchParams.get("state") || "";
        if (!code || !validState(state)) {
          return htmlResponse(
            renderCallbackErrorHtml(
              "授权信息不完整，请返回梨课程重新连接。",
              {
                appRedirectUri: githubAppRedirectUri(env),
                errorCode: "invalid_callback",
              }
            ),
            400
          );
        }
        return htmlResponse(
          renderOAuthCallbackHtml({
            title: "GitHub 授权成功",
            code,
            state,
            appRedirectUri: githubAppRedirectUri(env),
          })
        );
      }

      if (path === "/github/setup") {
        if (!githubConfigured(env)) {
          return htmlResponse(
            renderCallbackErrorHtml(
              "GitHub 授权服务暂时不可用，请稍后重试。",
              {
                appRedirectUri: githubAppRedirectUri(env),
                errorCode: "service_unavailable",
              }
            ),
            500
          );
        }
        const query = new URLSearchParams({ setup: "1" });
        const installationId =
          requestUrl.searchParams.get("installation_id") || "";
        const setupAction = requestUrl.searchParams.get("setup_action") || "";
        if (installationId) query.set("installation_id", installationId);
        if (setupAction) query.set("setup_action", setupAction);
        return htmlResponse(
          renderAppCallbackHtml({
            title: "GitHub App 安装完成",
            message: "GitHub App 已连接，正在返回梨课程刷新私有仓库列表。",
            query,
            appRedirectUri: githubAppRedirectUri(env),
          })
        );
      }

      const action = requestUrl.searchParams.get("action") || "";
      if (action === "github_authorize") {
        if (!githubConfigured(env)) {
          return jsonResponse(
            { success: false, error: "GitHub server configuration missing" },
            500
          );
        }
        try {
          return Response.redirect(githubAuthorizationUrl(requestUrl, env), 302);
        } catch (error) {
          return jsonResponse(
            { success: false, error: String(error?.message || error) },
            400
          );
        }
      }
      if (action === "github_config") {
        return jsonResponse({
          success: githubConfigured(env),
          provider: "github",
          configured: githubConfigured(env),
          app_redirect_uri: githubAppRedirectUri(env),
          install_url: githubInstallUrl(env),
        }, githubConfigured(env) ? 200 : 500);
      }

      if (action === "config") {
        if (!baiduConfigured(env)) {
          return jsonResponse(
            { success: false, error: "Server configuration missing" },
            500
          );
        }
        return jsonResponse({
          success: true,
          app_name: env.BAIDU_APP_NAME,
          scope: "basic,netdisk",
        });
      }
      if (action === "authorize") {
        if (!baiduConfigured(env)) {
          return jsonResponse(
            { success: false, error: "Server configuration missing" },
            500
          );
        }
        return Response.redirect(baiduAuthorizationUrl(requestUrl, env), 302);
      }

      const code = requestUrl.searchParams.get("code");
      if (code) {
        if (!baiduConfigured(env)) {
          return htmlResponse(
            renderCallbackErrorHtml("Baidu server configuration missing"),
            500
          );
        }
        return htmlResponse(
          renderOAuthCallbackHtml({
            title: "百度网盘授权成功",
            code,
            state: requestUrl.searchParams.get("state") || "",
            appRedirectUri: "likecheng://oauth/baidu",
          })
        );
      }

      const accept = request.headers.get("Accept") || "";
      if (accept.includes("text/html")) {
        return htmlResponse(renderStatusHtml());
      }
      return jsonResponse({
        service: "LiKeCheng OAuth Gateway",
        status: "operational",
        providers: ["baidu", "github"],
        privacy: "stateless-token-exchange",
      });
    }

    if (request.method !== "POST") {
      return jsonResponse(
        { success: false, error: `Method ${request.method} not allowed` },
        405,
        { Allow: "GET, POST, OPTIONS" }
      );
    }

    let body;
    try {
      body = await request.json();
    } catch {
      return jsonResponse(
        { success: false, error: "Invalid JSON payload" },
        400
      );
    }

    const provider = String(body.provider || "baidu").toLowerCase();
    if (provider === "github") {
      return exchangeGithubToken(body, env);
    }
    if (provider === "baidu") {
      if (!baiduConfigured(env)) {
        return jsonResponse(
          { success: false, error: "Server configuration missing" },
          500
        );
      }
      return exchangeBaiduToken(body, env);
    }
    return jsonResponse(
      { success: false, error: `Unsupported provider: ${provider}` },
      400
    );
  },
};
