import { z } from "astro/zod";

const ThumbnailPath = z.union([
  z.url(),
  z.string().regex(/^\/thumbnails\/.+/, "Expected a /thumbnails/ asset path"),
  z.literal(""),
]);

const ServerAddress = z.string().trim().refine((address) => {
  const [authority] = address.split("/", 1);
  return (
    !!authority &&
    !authority.endsWith(":") &&
    !/[?#@]/.test(authority) &&
    !/[\s\\]/.test(address) &&
    URL.canParse(`https://${address}`)
  );
}, "Expected a server host with an optional port and path");

const ServerStatusObject = z.looseObject({
  description: z.string().optional(),
  hasThumbnail: z.boolean().optional(),
  maxPlayers: z.number().int().nullish(),
  currentPlayers: z.number().int().nonnegative(),
  packsSignature: z.record(z.string(), z.unknown()).optional(),
});

export type ServerStatus = z.infer<typeof ServerStatusObject>;

export const ServerObject = z.looseObject({
  address: ServerAddress,
  thumbnail: ThumbnailPath.optional(),
  secure: z.boolean().optional(),
  highlighted: z.boolean().optional(),
  remote: z.boolean().optional(),
  status: ServerStatusObject.nullish().catch(undefined),
});

export type Server = z.infer<typeof ServerObject>;

export function buildServerURL(server: Server, webSocket?: boolean): string {
  const isSecure = server.secure !== false;
  const protocol = (webSocket ? "ws": "http") + (isSecure ? "s" : "");
  const [hostPort, ...segments] = server.address.split("/");
  const path = segments.length ? `/${segments.join("/")}` : "";
  const hostWithPort = hostPort.includes(":") ? hostPort : `${hostPort}:28006`;
  return `${protocol}://${hostWithPort}${path}`;
}
