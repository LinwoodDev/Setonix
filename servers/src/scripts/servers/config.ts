import { REMOTE_URLS } from "astro:env/server";
import { loadServers } from "./list";

export function loadServersFromConfig() {
  return loadServers(REMOTE_URLS?.split(","));
}
