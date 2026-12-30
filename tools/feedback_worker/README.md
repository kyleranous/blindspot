# Blindspot Feedback Relay (Cloudflare Worker)

Converts in-app tester bug reports and feature requests from **Blindspot** into formatted GitHub Issues on `kyleranous/blindspot` — **with zero GitHub account required for testers**.

## 3-Minute Free Deploy

1. **Create a Fine-Grained GitHub Personal Access Token:**
   - GitHub → Settings → Developer settings → Personal access tokens → **Fine-grained tokens** → **Generate new token**
   - **Repository access:** Only select repositories → `kyleranous/blindspot`
   - **Repository permissions:** `Issues: Read and write` (leave everything else *No access*)

2. **Deploy to Cloudflare Workers (Free Tier: 100,000 req/day):**
   ```bash
   cd tools/feedback_worker
   npx wrangler login
   npx wrangler secret put GITHUB_TOKEN   # paste your fine-grained PAT
   npx wrangler deploy
   ```
   Copy the deployed URL printed by Wrangler, e.g.:
   `https://blindspot-feedback.<your-subdomain>.workers.dev`

3. **Connect Blindspot to Your Worker URL:**
   - Paste `<your-worker-url>/submit` into `FeedbackReporter.ENDPOINT_URL` in `scripts/core/feedback_reporter.gd` before building a release.
   - *(For instant local testing without recompiling, you can also set env var `BLINDSPOT_FEEDBACK_URL` or put the URL in `user://feedback_endpoint.txt`.)*

## Security & Spam Protection
- `GITHUB_TOKEN` lives strictly as an encrypted Cloudflare Secret — it is **never** shipped in the Blindspot binary.
- Enforces `16 KB` max payload, `X-Blindspot-Client` header check, `@mention` neutralization, and IP burst rate-limiting (`5 reports / 10 min`).
