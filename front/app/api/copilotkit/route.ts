// app/api/copilotkit/route.ts
import {
    CopilotRuntime,
    ExperimentalEmptyAdapter,
    copilotRuntimeNextJSAppRouterEndpoint,
} from "@copilotkit/runtime";
import { LangGraphHttpAgent } from "@copilotkit/runtime/langgraph";
import { NextRequest } from "next/server";
import { createClient } from "@/lib/supabase/server";

const serviceAdapter = new ExperimentalEmptyAdapter();
const agentUrl = (
    process.env.LANGGRAPH_URL ||
    process.env.NEXT_PUBLIC_AGENT_URL ||
    "http://localhost:8223"
).replace(/\/+$/, "");

export const GET = async () => {
    return Response.json({
        status: "ok",
        agentUrl,
        agents: ["praxis", "upskill"],
    });
};

export const POST = async (req: NextRequest) => {
    const supabase = await createClient();
    const { data: { user }, error: userError } = await supabase.auth.getUser();
    const { data: { session }, error: sessionError } = await supabase.auth.getSession();
    if (userError || !user || sessionError || !session?.access_token) {
        return Response.json({ error: "Please sign in to use the assistant." }, { status: 401 });
    }
    const agentConfig = {
        url: agentUrl,
        headers: { authorization: `Bearer ${session.access_token}` },
    };
    const runtime = new CopilotRuntime({
        agents: {
            praxis: new LangGraphHttpAgent(agentConfig),
            upskill: new LangGraphHttpAgent(agentConfig),
        },
    });
    const { handleRequest } = copilotRuntimeNextJSAppRouterEndpoint({
        runtime,
        serviceAdapter,
        endpoint: "/api/copilotkit",
    });
    return handleRequest(req);
};
