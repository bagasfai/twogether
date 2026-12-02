import { getCurrentUser } from "@/lib/dal/user";
import { buildAccountExport } from "@/lib/dal/account-export";
import { jakartaDateString } from "@/lib/format/datetime";

const NO_STORE = { "Cache-Control": "private, no-store" };

export async function GET(): Promise<Response> {
  const user = await getCurrentUser();
  if (!user) {
    return Response.json({ error: "unauthorized" }, { status: 401, headers: NO_STORE });
  }

  try {
    const data = await buildAccountExport(user.id);
    return new Response(JSON.stringify(data, null, 2), {
      headers: {
        "Content-Type": "application/json; charset=utf-8",
        "Content-Disposition": `attachment; filename="twogether-export-${jakartaDateString()}.json"`,
        ...NO_STORE,
      },
    });
  } catch (err) {
    console.error("[account] export failed", err);
    return Response.json({ error: "export_failed" }, { status: 500, headers: NO_STORE });
  }
}
