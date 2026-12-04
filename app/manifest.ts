import type { MetadataRoute } from "next";
import { BACKGROUND_COLOR, THEME_COLOR } from "@/lib/pwa/theme";

export default function manifest(): MetadataRoute.Manifest {
  return {
    id: "/",
    name: "Jakbar Twogether",
    short_name: "Twogether",
    description: "Badminton community operations platform",
    start_url: "/dashboard",
    scope: "/",
    display: "standalone",
    lang: "en",
    theme_color: THEME_COLOR,
    background_color: BACKGROUND_COLOR,
    icons: [
      { src: "/icons/icon-192.png", sizes: "192x192", type: "image/png", purpose: "any" },
      { src: "/icons/icon-512.png", sizes: "512x512", type: "image/png", purpose: "any" },
      {
        src: "/icons/icon-maskable-512.png",
        sizes: "512x512",
        type: "image/png",
        purpose: "maskable",
      },
    ],
  };
}
