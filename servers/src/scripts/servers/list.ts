import { NodeCache } from "@cacheable/node-cache";
import { z } from "astro/zod";
import { ServerObject, type Server } from "./utils.ts";
import localServers from "../../data/servers.json" with { type: "json" };

// Cache with 10 minutes TTL
const cache = new NodeCache<Server[]>({ stdTTL: 60 * 10 });
const remoteList = z.object({ servers: z.array(z.unknown()) });
const remoteTimeoutMs = 3_000;

async function fetchRemoteServers(
  url: string,
  timeoutMs: number,
): Promise<Server[]> {
  const cached = cache.get(url);
  if (cached) return cached;

  const res = await fetch(url, { signal: AbortSignal.timeout(timeoutMs) });
  if (!res.ok) {
    await res.body?.cancel();
    throw new Error(`HTTP ${res.status}`);
  }

  const { servers: entries } = remoteList.parse(await res.json());
  const servers = entries.flatMap((entry) => {
    const parsed = ServerObject.safeParse(entry);
    return parsed.success ? [{ ...parsed.data, remote: true }] : [];
  });
  if (entries.length && !servers.length) {
    throw new Error("The list contains no valid server entries");
  }
  cache.set(url, servers);
  return servers;
}

export async function loadServers(
  remoteUrls: string[] = [],
  timeoutMs = remoteTimeoutMs,
): Promise<Server[]> {
  const urls = remoteUrls.map((url) => url.trim()).filter(Boolean);
  const lists = await Promise.all(
    urls.map(async (url) => {
      try {
        return await fetchRemoteServers(url, timeoutMs);
      } catch (error) {
        console.warn(`Skipping remote server list ${url}`, error);
        return [];
      }
    }),
  );
  return [...localServers, ...lists.flat()];
}
