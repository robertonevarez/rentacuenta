"use client";

import { PageLoading } from "../_components/page-loading";
import { isUrlToken } from "@/lib/tokens";
import type { InviteResult } from "@/lib/types";
import { useRpcOnce } from "@/lib/use-rpc-once";
import { useUrlToken } from "@/lib/use-url-token";
import { InviteView } from "./invite-view";

const UNAVAILABLE: InviteResult = { status: "unavailable" };

/** `/i/<token>`: reads the token from the address bar and asks `invites:getPublic`. */
export function InviteShell() {
  const token = useUrlToken("i");
  const valid = typeof token === "string" && isUrlToken(token);
  const { data, error } = useRpcOnce<InviteResult>("invites:getPublic", valid ? { token } : "skip");
  if (token === undefined) return <PageLoading />;
  if (!valid) return <InviteView invite={UNAVAILABLE} />;
  if (data) return <InviteView invite={data} />;
  return error ? <p className="pay-help">No se pudo cargar esta invitación. Intenta de nuevo.</p> : <PageLoading />;
}
