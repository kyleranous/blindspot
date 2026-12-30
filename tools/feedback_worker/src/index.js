/**
 * Blindspot Tester Feedback -> GitHub Issues Relay (Cloudflare Worker)
 *
 * Accepts anonymous or named feedback reports directly from the Blindspot desktop simulator
 * (zero GitHub account required for testers!) and automatically opens formatted GitHub Issues
 * on kyleranous/blindspot using an encrypted fine-grained PAT secret (`GITHUB_TOKEN`).
 */

const MAX_BODY_BYTES = 16 * 1024;
const RATE_WINDOW_MS = 10 * 60 * 1000; // 10 minutes
const MAX_SUBMISSIONS_PER_WINDOW = 5;

// Best-effort isolate-local rate limiter (protects against burst spam on free tier)
const ipHits = new Map();

function checkRateLimit(ip) {
  const now = Date.now();
  const prev = (ipHits.get(ip) || []).filter((ts) => now - ts < RATE_WINDOW_MS);
  if (prev.length >= MAX_SUBMISSIONS_PER_WINDOW) {
    ipHits.set(ip, prev);
    return false;
  }
  prev.push(now);
  ipHits.set(ip, prev);
  if (ipHits.size > 500) {
    for (const [k, list] of ipHits.entries()) {
      if (list.every((ts) => now - ts >= RATE_WINDOW_MS)) ipHits.delete(k);
    }
  }
  return true;
}

function cleanText(str, maxLen) {
  if (typeof str !== "string") return "";
  return str
    .replace(/\r\n/g, "\n")
    .replace(/```/g, "'''")
    .replace(/(^|\s)@([a-zA-Z0-9_-]+)/g, "$1`@$2`")
    .trim()
    .slice(0, maxLen);
}

function jsonResponse(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json",
      "Access-Control-Allow-Origin": "*",
      "Access-Control-Allow-Methods": "POST, GET, OPTIONS",
      "Access-Control-Allow-Headers": "Content-Type, X-Blindspot-Client",
    },
  });
}

function buildIssueBody(payload) {
  const category = cleanText(payload.category || "bug", 32).toLowerCase();
  const description = cleanText(payload.description || "", 4000);
  const steps = cleanText(payload.steps || "", 2000);
  const reporter = cleanText(payload.reporter || "", 120);
  const includeDiag = payload.include_diagnostics !== false;
  const diag = typeof payload.diagnostics === "object" && payload.diagnostics ? payload.diagnostics : null;

  const parts = [];
  parts.push(`### Tester Submission (${category.toUpperCase()})`);
  if (reporter) {
    parts.push(`**Reported by:** ${reporter}`);
  } else {
    parts.push(`**Reported by:** Anonymous Alpha Tester (in-app)`);
  }
  parts.push("");
  parts.push(description || "_(No description provided)_");

  if (steps) {
    parts.push("");
    parts.push("### Steps to Reproduce");
    parts.push(steps);
  }

  if (includeDiag && diag) {
    const version = cleanText(String(diag.version ?? "unknown"), 32);
    const osName = cleanText(String(diag.os ?? "unknown"), 32);
    const gpu = cleanText(String(diag.gpu ?? "unknown"), 120);
    const envName = cleanText(String(diag.environment ?? "unknown"), 64);
    const airframe = cleanText(String(diag.airframe ?? "unknown"), 64);
    const massG = Number(diag.mass_g || 0).toFixed(0);
    const tw = Number(diag.tw_ratio || 0).toFixed(2);
    const activeSlam = cleanText(String(diag.active_slam ?? "NONE"), 64);
    const modules = Array.isArray(diag.modules)
      ? diag.modules.map((m) => cleanText(String(m), 40)).filter(Boolean).join(", ")
      : "";
    const fps = Number(diag.fps || 0);
    const draws = Number(diag.draw_calls || 0);
    const logs = Array.isArray(diag.recent_audit_log)
      ? diag.recent_audit_log.slice(-10).map((l) => cleanText(String(l), 180)).join("\n")
      : "";

    parts.push("");
    parts.push("### Auto-Captured Blindspot Diagnostics");
    parts.push(`- **Version:** \`v${version}\``);
    parts.push(`- **OS / GPU:** \`${osName}\` · \`${gpu}\``);
    parts.push(`- **Environment:** \`${envName}\``);
    parts.push(`- **Airframe:** \`${airframe}\` (\`${massG}g\`, \`T/W ${tw}\`)`);
    parts.push(`- **Active SLAM:** \`${activeSlam}\` | **Modules:** \`${modules || "none"}\``);
    parts.push(`- **Perf:** \`${fps} FPS\` · \`${draws} draw calls\``);
    if (logs) {
      parts.push("");
      parts.push("<details><summary>Recent Audit Log</summary>");
      parts.push("");
      parts.push("```text");
      parts.push(logs);
      parts.push("```");
      parts.push("</details>");
    }
  }

  parts.push("");
  parts.push("---");
  parts.push("_Submitted directly from the Blindspot Simulator (no GitHub account required)._");
  return parts.join("\n");
}

function resolveLabels(category) {
  switch ((category || "").toLowerCase()) {
    case "bug":
      return ["bug", "tester-feedback"];
    case "feature":
      return ["enhancement", "tester-feedback"];
    default:
      return ["tester-feedback"];
  }
}

export default {
  async fetch(request, env) {
    if (request.method === "OPTIONS") {
      return new Response(null, {
        status: 204,
        headers: {
          "Access-Control-Allow-Origin": "*",
          "Access-Control-Allow-Methods": "POST, GET, OPTIONS",
          "Access-Control-Allow-Headers": "Content-Type, X-Blindspot-Client",
        },
      });
    }

    const url = new URL(request.url);
    if (request.method === "GET" && (url.pathname === "/" || url.pathname === "/health")) {
      return jsonResponse({
        ok: true,
        service: "blindspot-feedback",
        repo: `${env.GITHUB_OWNER || "kyleranous"}/${env.GITHUB_REPO || "blindspot"}`,
      });
    }

    if (request.method !== "POST" || url.pathname !== "/submit") {
      return jsonResponse({ ok: false, error: "Not found" }, 404);
    }

    if (env.CLIENT_TOKEN) {
      const provided = request.headers.get("X-Blindspot-Client") || "";
      if (provided !== env.CLIENT_TOKEN) {
        return jsonResponse({ ok: false, error: "Unauthorized client" }, 403);
      }
    }

    if (!env.GITHUB_TOKEN) {
      return jsonResponse({ ok: false, error: "Server missing GITHUB_TOKEN secret" }, 500);
    }

    const clientIp = request.headers.get("CF-Connecting-IP") || "unknown";
    if (!checkRateLimit(clientIp)) {
      return jsonResponse(
        { ok: false, error: "Rate limit exceeded. Please wait a few minutes before sending another report." },
        429
      );
    }

    const rawText = await request.text();
    if (rawText.length > MAX_BODY_BYTES) {
      return jsonResponse({ ok: false, error: "Payload too large" }, 413);
    }

    let payload;
    try {
      payload = JSON.parse(rawText);
    } catch {
      return jsonResponse({ ok: false, error: "Invalid JSON body" }, 400);
    }

    const title = cleanText(payload.title || "", 120);
    const description = cleanText(payload.description || "", 4000);
    if (title.length < 3 || description.length < 5) {
      return jsonResponse({ ok: false, error: "Please include a short title and description." }, 400);
    }

    const version = cleanText(String(payload?.diagnostics?.version || payload.version || ""), 24);
    const category = cleanText(payload.category || "bug", 24).toLowerCase();
    const prefix = version ? `[v${version}]` : "[Blindspot]";
    const issueTitle = `${prefix} ${title}`;
    const issueBody = buildIssueBody(payload);
    const labels = resolveLabels(category);

    const owner = env.GITHUB_OWNER || "kyleranous";
    const repo = env.GITHUB_REPO || "blindspot";

    const ghResp = await fetch(`https://api.github.com/repos/${owner}/${repo}/issues`, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${env.GITHUB_TOKEN}`,
        Accept: "application/vnd.github+json",
        "User-Agent": "blindspot-feedback-worker",
        "X-GitHub-Api-Version": "2022-11-28",
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        title: issueTitle,
        body: issueBody,
        labels,
      }),
    });

    if (!ghResp.ok) {
      const errText = await ghResp.text();
      return jsonResponse(
        { ok: false, error: `GitHub API error (${ghResp.status})`, detail: errText.slice(0, 300) },
        502
      );
    }

    const issue = await ghResp.json();
    return jsonResponse(
      {
        ok: true,
        issue_number: issue.number,
        issue_url: issue.html_url,
      },
      201
    );
  },
};
