import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const allowedOrigin = Deno.env.get("ALLOWED_ORIGIN")?.trim() || "*";

const corsHeaders = {
  "Access-Control-Allow-Origin": allowedOrigin,
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function respond(body: Record<string, unknown>, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (request.method !== "POST") {
    return respond({ error: "Method not allowed." }, 405);
  }

  const authorization = request.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) {
    return respond({ error: "Authentication required." }, 401);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !anonKey || !serviceRoleKey) {
    return respond({ error: "Supabase function secrets are not configured." }, 500);
  }

  const userClient = createClient(supabaseUrl, anonKey, {
    auth: { autoRefreshToken: false, persistSession: false },
    global: { headers: { Authorization: authorization } },
  });
  const token = authorization.slice("Bearer ".length);
  const { data: userData, error: userError } = await userClient.auth.getUser(token);
  if (userError || !userData.user) {
    return respond({ error: "Invalid session." }, 401);
  }

  const { data: actorProfile, error: actorError } = await userClient
    .from("profiles")
    .select("role, company_id, is_active")
    .eq("id", userData.user.id)
    .maybeSingle();
  if (actorError) {
    return respond({ error: "Could not verify administrator permissions." }, 500);
  }
  const isGlobalAdmin =
    actorProfile?.role === "global_admin" && actorProfile.is_active === true;
  const actorCompanyId =
    typeof actorProfile?.company_id === "string"
      ? actorProfile.company_id
      : null;
  const isCompanyAdmin =
    actorProfile?.role === "admin" &&
    actorProfile.is_active === true &&
    actorCompanyId !== null;
  if (!isGlobalAdmin && !isCompanyAdmin) {
    return respond({ error: "Administrator access required." }, 403);
  }
  if (isCompanyAdmin) {
    const { data: company, error: companyError } = await userClient
      .from("companies")
      .select("id")
      .eq("id", actorCompanyId)
      .eq("is_active", true)
      .maybeSingle();
    if (companyError) {
      return respond({ error: "Could not verify company access." }, 500);
    }
    if (!company) {
      return respond({ error: "The administrator's company is inactive." }, 403);
    }
  }

  let payload: Record<string, unknown>;
  try {
    payload = await request.json();
  } catch {
    return respond({ error: "Invalid JSON request body." }, 400);
  }

  const adminClient = createClient(supabaseUrl, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const action = payload.action;

  if (action === "list") {
    const { data, error } = await adminClient.rpc("list_admin_directory", {
      p_company_id: isGlobalAdmin ? null : actorCompanyId,
    });
    if (error) {
      return respond({ error: error.message }, 500);
    }
    return respond({ users: data ?? [] });
  }

  if (action === "archive") {
    const kind = payload.kind;
    const id = typeof payload.id === "string" ? payload.id : "";
    if (
      !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i
        .test(id) ||
      (kind !== "company" && kind !== "passenger" && kind !== "user")
    ) {
      return respond({ error: "Invalid archive request." }, 400);
    }

    if (kind === "company") {
      if (!isGlobalAdmin) {
        return respond({ error: "Only a global administrator can archive companies." }, 403);
      }
    } else if (kind === "passenger") {
      const { data: passenger, error: passengerError } = await adminClient
        .from("employees")
        .select("id, company_id")
        .eq("id", id)
        .is("archived_at", null)
        .maybeSingle();
      if (passengerError) return respond({ error: passengerError.message }, 500);
      if (!passenger) return respond({ error: "Passenger not found." }, 404);
      if (!isGlobalAdmin && passenger.company_id !== actorCompanyId) {
        return respond({ error: "You can only manage passengers in your company." }, 403);
      }
    } else {
      if (id === userData.user.id) {
        return respond({ error: "You cannot archive your own account." }, 403);
      }
      const { data: target, error: targetError } = await adminClient
        .from("profiles")
        .select("role, company_id")
        .eq("id", id)
        .is("archived_at", null)
        .maybeSingle();
      if (targetError) return respond({ error: targetError.message }, 500);
      if (!target) return respond({ error: "User not found." }, 404);
      if (target.role === "global_admin") {
        return respond({ error: "Global administrators cannot be archived here." }, 403);
      }
      if (!isGlobalAdmin && target.company_id !== actorCompanyId) {
        return respond({ error: "You can only manage users in your company." }, 403);
      }
      if (!isGlobalAdmin && target.role === "admin") {
        return respond({ error: "Only a global administrator can archive administrators." }, 403);
      }
    }

    const { error } = await adminClient.rpc("archive_admin_record", {
      p_kind: kind,
      p_id: id,
    });
    if (error) {
      const status = error.code === "P0002" ? 404 : 400;
      return respond({ error: error.message }, status);
    }
    return respond({ ok: true });
  }

  if (action === "invite") {
    const email = typeof payload.email === "string" ? payload.email.trim() : "";
    const fullName =
      typeof payload.full_name === "string" ? payload.full_name.trim() : "";
    const companyId =
      typeof payload.company_id === "string" ? payload.company_id : "";
    const role = payload.role;
    const employeeId =
      typeof payload.employee_id === "string" ? payload.employee_id : "";
    if (
      !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) ||
      fullName.length === 0 ||
      !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i
        .test(companyId) ||
      (role !== "operator" && role !== "admin" && role !== "employee") ||
      (role === "employee"
        ? !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i
            .test(employeeId)
        : employeeId.length > 0)
    ) {
      return respond({ error: "Invalid invitation details." }, 400);
    }

    if (!isGlobalAdmin && companyId !== actorCompanyId) {
      return respond({ error: "You can only manage users in your company." }, 403);
    }

    const { data: company, error: companyError } = await adminClient
      .from("companies")
      .select("id")
      .eq("id", companyId)
      .eq("is_active", true)
      .maybeSingle();
    if (companyError) {
      return respond({ error: companyError.message }, 500);
    }
    if (!company) {
      return respond({ error: "Select an active company." }, 400);
    }

    if (role === "employee") {
      const { data: employee, error: employeeError } = await adminClient
        .from("employees")
        .select("id, email")
        .eq("id", employeeId)
        .eq("company_id", companyId)
        .eq("is_active", true)
        .maybeSingle();
      if (employeeError) {
        return respond({ error: employeeError.message }, 500);
      }
      if (!employee) {
        return respond({ error: "Select an active employee in this company." }, 400);
      }
      if (typeof employee.email !== "string" ||
          employee.email.trim().toLowerCase() !== email.toLowerCase()) {
        return respond({ error: "The invitation email must match the passenger email." }, 400);
      }

      const { data: linkedProfile, error: linkedError } = await adminClient
        .from("profiles")
        .select("id")
        .eq("employee_id", employeeId)
        .maybeSingle();
      if (linkedError) {
        return respond({ error: linkedError.message }, 500);
      }
      if (linkedProfile) {
        return respond({ error: "This employee already has a login." }, 409);
      }
    }

    const { data: inviteData, error: inviteError } =
      await adminClient.auth.admin.inviteUserByEmail(email, {
        data: { full_name: fullName },
      });
    if (inviteError) {
      if (role === "employee") {
        await adminClient
          .from("employees")
          .update({ invitation_status: "failed" })
          .eq("id", employeeId);
      }
      return respond({ error: inviteError.message }, 400);
    }
    if (!inviteData.user) {
      return respond({ error: "Supabase did not return the invited user." }, 500);
    }

    const { error: profileError } = await adminClient.from("profiles").insert({
      id: inviteData.user.id,
      company_id: companyId,
      employee_id: role === "employee" ? employeeId : null,
      role,
      full_name: fullName,
      is_active: true,
    });
    if (profileError) {
      const { error: rollbackError } = await adminClient.auth.admin.deleteUser(
        inviteData.user.id,
      );
      return respond({
        error: rollbackError
          ? `Profile creation failed: ${profileError.message}. User cleanup failed: ${rollbackError.message}.`
          : `Profile creation failed; the invitation was rolled back: ${profileError.message}`,
      }, 500);
    }
    if (role === "employee") {
      const { error: invitationStatusError } = await adminClient
        .from("employees")
        .update({
          invitation_status: "sent",
          invitation_sent_at: new Date().toISOString(),
        })
        .eq("id", employeeId);
      if (invitationStatusError) {
        return respond({
          user_id: inviteData.user.id,
          warning: "The invitation was sent, but its status could not be saved.",
        });
      }
    }
    return respond({ user_id: inviteData.user.id, invitation_status: "sent" });
  }

  if (action === "save-profile") {
    const userId = typeof payload.user_id === "string" ? payload.user_id : "";
    const fullName =
      typeof payload.full_name === "string" ? payload.full_name.trim() : "";
    const companyId =
      typeof payload.company_id === "string" ? payload.company_id : "";
    const role = payload.role;
    const employeeId =
      typeof payload.employee_id === "string" ? payload.employee_id : "";
    const isActive = payload.is_active;
    if (
      !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i
        .test(userId) ||
      userId === userData.user.id ||
      fullName.length === 0 ||
      !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i
        .test(companyId) ||
      (role !== "operator" && role !== "admin" && role !== "employee") ||
      (role === "employee"
        ? !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i
            .test(employeeId)
        : employeeId.length > 0) ||
      typeof isActive !== "boolean"
    ) {
      return respond({ error: "Invalid profile details." }, 400);
    }

    if (!isGlobalAdmin && companyId !== actorCompanyId) {
      return respond({ error: "You can only manage users in your company." }, 403);
    }

    const { data: company, error: companyError } = await adminClient
      .from("companies")
      .select("id")
      .eq("id", companyId)
      .eq("is_active", true)
      .maybeSingle();
    if (companyError) {
      return respond({ error: companyError.message }, 500);
    }
    if (!company) {
      return respond({ error: "Select an active company." }, 400);
    }

    const { data: targetProfile, error: targetError } = await adminClient
      .from("profiles")
      .select("role, company_id, archived_at")
      .eq("id", userId)
      .maybeSingle();
    if (targetError) {
      return respond({ error: targetError.message }, 500);
    }
    if (targetProfile?.archived_at != null) {
      return respond({ error: "Archived users cannot be modified." }, 409);
    }
    if (targetProfile?.role === "global_admin") {
      return respond({ error: "Global administrator profiles cannot be changed here." }, 403);
    }
    if (!isGlobalAdmin && targetProfile?.company_id !== actorCompanyId) {
      return respond({ error: "You can only manage users in your company." }, 403);
    }

    if (role === "employee") {
      const { data: employee, error: employeeError } = await adminClient
        .from("employees")
        .select("id")
        .eq("id", employeeId)
        .eq("company_id", companyId)
        .eq("is_active", true)
        .maybeSingle();
      if (employeeError) {
        return respond({ error: employeeError.message }, 500);
      }
      if (!employee) {
        return respond({ error: "Select an active employee in this company." }, 400);
      }

      const { data: linkedProfile, error: linkedError } = await adminClient
        .from("profiles")
        .select("id")
        .eq("employee_id", employeeId)
        .neq("id", userId)
        .maybeSingle();
      if (linkedError) {
        return respond({ error: linkedError.message }, 500);
      }
      if (linkedProfile) {
        return respond({ error: "This employee already has a login." }, 409);
      }
    }

    const { error: saveError } = await adminClient.from("profiles").upsert({
      id: userId,
      company_id: companyId,
      employee_id: role === "employee" ? employeeId : null,
      role,
      full_name: fullName,
      is_active: isActive,
    });
    if (saveError) {
      return respond({ error: saveError.message }, 400);
    }
    return respond({ ok: true });
  }

  return respond({ error: "Unknown action." }, 400);
});
