import { httpRouter } from "convex/server";
import { internal } from "./_generated/api";
import { httpAction } from "./_generated/server";
import { webhookSecret } from "./lib/env";
import { FAKE_WEBHOOK_ID_PREFIX } from "./pey/fake";
import { verifyWebhook } from "./pey/signature";

const http = httpRouter();

function json(status: number, body: unknown) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json" },
  });
}

http.route({
  path: "/pey/webhook",
  method: "POST",
  handler: httpAction(async (ctx, request) => {
    const rawBody = await request.text();
    const headers = {
      id: request.headers.get("webhook-id"),
      timestamp: request.headers.get("webhook-timestamp"),
      signature: request.headers.get("webhook-signature"),
    };
    if (!headers.id || !headers.timestamp || !headers.signature) {
      return json(400, { error: "missing_headers" });
    }
    const secret = webhookSecret();
    if (!secret) {
      console.error("PEY_WEBHOOK_SECRET is not set; rejecting webhook");
      return json(500, { error: "not_configured" });
    }
    const verified = await verifyWebhook(secret, headers, rawBody, Date.now());
    if (verified !== "ok") {
      console.warn(`Rejected webhook ${headers.id}: ${verified}`);
      return json(401, { error: verified });
    }
    try {
      JSON.parse(rawBody);
    } catch {
      console.warn(`Webhook ${headers.id} has an invalid JSON body`);
      return json(400, { error: "invalid_json" });
    }
    try {
      const { outcome } = await ctx.runMutation(internal.pey.webhook.process, {
        webhookId: headers.id,
        rawBody,
        simulated: headers.id.startsWith(FAKE_WEBHOOK_ID_PREFIX),
      });
      return json(200, { outcome });
    } catch (e) {
      console.error(`Webhook ${headers.id} failed`, e);
      return json(500, { error: "processing_failed" });
    }
  }),
});

export default http;
