"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { centsToDecimal, decimalToCents } from "@/lib/finance/money";

type SalonRole = "owner" | "admin" | "manager" | "employee";

async function authorizedSalon(allowedRoles: SalonRole[] = ["owner", "admin", "manager"]) {
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");

  const { data: profile, error } = await supabase
    .from("profiles")
    .select("salon_id, role, employee_id")
    .eq("id", user.id)
    .maybeSingle();
  if (error) throw new Error(error.message);
  if (!profile?.salon_id) redirect("/onboarding");
  if (!allowedRoles.includes(profile.role as SalonRole)) {
    throw new Error("Your role is not permitted to perform this operation.");
  }

  return {
    supabase,
    salonId: profile.salon_id,
    userId: user.id,
    role: profile.role as SalonRole,
    employeeId: profile.employee_id
  };
}

function requiredText(formData: FormData, name: string, label: string): string {
  const value = String(formData.get(name) ?? "").trim();
  if (!value) throw new Error(`${label} is required.`);
  return value;
}

function idempotencyKey(formData: FormData): string {
  const key = requiredText(formData, "idempotency_key", "Idempotency key");
  if (key.length < 16 || key.length > 120) throw new Error("Invalid idempotency key.");
  return key;
}

export async function registerSalon(formData: FormData) {
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");
  const name = requiredText(formData, "name", "Salon name");
  const { error } = await supabase.rpc("register_salon", { p_name: name });
  if (error) throw new Error(error.message);
  revalidatePath("/");
  redirect("/");
}

export async function assignSalonMember(formData: FormData) {
  const { supabase } = await authorizedSalon(["owner", "admin"]);
  const email = requiredText(formData, "email", "Email address");
  const role = requiredText(formData, "role", "Role");
  if (!["admin", "manager", "employee"].includes(role)) throw new Error("Invalid salon role.");
  const employeeId = role === "admin"
    ? null
    : requiredText(formData, "employee_id", "Employee");
  const { error } = await supabase.rpc("assign_salon_member", {
    p_email: email,
    p_employee_id: employeeId,
    p_role: role
  });
  if (error) throw new Error(error.message);
  revalidatePath("/settings");
}

export async function changeSalonMemberRole(formData: FormData) {
  const { supabase } = await authorizedSalon(["owner", "admin"]);
  const userId = requiredText(formData, "user_id", "Member");
  const role = requiredText(formData, "role", "Role");
  if (!["owner", "admin", "manager", "employee"].includes(role)) throw new Error("Invalid salon role.");
  const employeeId = role === "manager" || role === "employee"
    ? requiredText(formData, "employee_id", "Employee")
    : null;
  const { error } = await supabase.rpc("change_salon_member_role", {
    p_user_id: userId,
    p_role: role,
    p_employee_id: employeeId
  });
  if (error) throw new Error(error.message);
  revalidatePath("/settings");
}

export async function createEmployee(formData: FormData) {
  const { supabase, salonId } = await authorizedSalon(["owner", "admin"]);
  const fullName = requiredText(formData, "full_name", "Employee name");
  const { error } = await supabase.from("employees").insert({
    salon_id: salonId, full_name: fullName,
    phone: String(formData.get("phone") ?? "").trim() || null,
    email: String(formData.get("email") ?? "").trim() || null,
    position: String(formData.get("position") ?? "").trim() || null,
    employment_status: String(formData.get("employment_status") ?? "active"),
    date_joined: String(formData.get("date_joined") ?? new Date().toISOString().slice(0, 10)),
    notes: String(formData.get("notes") ?? "").trim() || null
  });
  if (error) throw new Error(error.message);
  revalidatePath("/employees");
  revalidatePath("/settings");
}

export async function createService(formData: FormData) {
  const { supabase, salonId } = await authorizedSalon(["owner", "admin"]);
  const name = requiredText(formData, "name", "Service name");
  const catalogueRaw = String(formData.get("catalogue_price") ?? "").trim();
  const cataloguePrice = catalogueRaw
    ? centsToDecimal(decimalToCents(catalogueRaw))
    : null;
  const { error } = await supabase.from("services").insert({
    salon_id: salonId, name,
    description: String(formData.get("description") ?? "").trim() || null,
    catalogue_price: cataloguePrice,
    is_active: true
  });
  if (error) throw new Error(error.message);
  revalidatePath("/services");
  revalidatePath("/transactions");
}

export async function recordAttendance(formData: FormData) {
  const { supabase, salonId, userId } = await authorizedSalon(["owner", "admin", "manager"]);
  const employeeId = requiredText(formData, "employee_id", "Employee");
  const attendanceDate = requiredText(formData, "attendance_date", "Date");
  const { error } = await supabase.from("attendance").upsert({
    salon_id: salonId, employee_id: employeeId, attendance_date: attendanceDate,
    status: String(formData.get("status") ?? "present"),
    check_in_time: String(formData.get("check_in_time") ?? "") || null,
    notes: String(formData.get("notes") ?? "").trim() || null,
    created_by: userId
  }, { onConflict: "employee_id,attendance_date" });
  if (error) throw new Error(error.message);
  revalidatePath("/attendance");
}

export async function recordTransaction(formData: FormData) {
  const { supabase, role, employeeId } = await authorizedSalon(["owner", "admin", "manager", "employee"]);
  const requestedEmployeeId = requiredText(formData, "employee_id", "Employee");
  const serviceId = requiredText(formData, "service_id", "Service");
  if (role === "employee" && requestedEmployeeId !== employeeId) {
    throw new Error("Employees may only record services assigned to themselves.");
  }

  const [employeeResult, serviceResult] = await Promise.all([
    supabase.from("employees").select("id").eq("id", requestedEmployeeId).single(),
    supabase.from("services").select("id").eq("id", serviceId).single()
  ]);
  if (employeeResult.error) throw new Error(employeeResult.error.message);
  if (serviceResult.error) throw new Error(serviceResult.error.message);

  const chargedCents = decimalToCents(requiredText(formData, "amount_charged", "Amount charged"));
  const discountCents = decimalToCents(String(formData.get("discount") ?? "0"));
  const paidCents = decimalToCents(String(formData.get("amount_paid") ?? "0"));
  if (discountCents > chargedCents) throw new Error("Discount cannot exceed the amount charged.");
  if (paidCents > chargedCents - discountCents) {
    throw new Error("Initial payment cannot exceed the net amount charged.");
  }

  const { error } = await supabase.rpc("record_service_transaction", {
    p_employee_id: requestedEmployeeId,
    p_service_id: serviceId,
    p_amount_charged: centsToDecimal(chargedCents),
    p_discount: centsToDecimal(discountCents),
    p_initial_payment: centsToDecimal(paidCents),
    p_initial_payment_method: String(formData.get("payment_method") ?? "Cash"),
    p_customer_id: null,
    p_idempotency_key: idempotencyKey(formData)
  });
  if (error) throw new Error(error.message);
  revalidatePath("/transactions");
  revalidatePath("/payments");
  revalidatePath("/");
  revalidatePath("/reports");
}

export async function recordPayment(formData: FormData) {
  const { supabase } = await authorizedSalon(["owner", "admin", "manager", "employee"]);
  const transactionId = requiredText(formData, "transaction_id", "Transaction");
  const amountCents = decimalToCents(requiredText(formData, "amount", "Amount"));
  if (amountCents <= 0) throw new Error("Payment must be a positive amount.");
  const { error } = await supabase.rpc("record_receipt", {
    p_transaction_id: transactionId,
    p_amount: centsToDecimal(amountCents),
    p_payment_method: String(formData.get("payment_method") ?? "Cash"),
    p_idempotency_key: idempotencyKey(formData),
    p_notes: String(formData.get("notes") ?? "").trim() || null
  });
  if (error) throw new Error(error.message);
  revalidatePath("/payments");
  revalidatePath("/transactions");
  revalidatePath("/");
  revalidatePath("/reports");
}

export async function recordRefund(formData: FormData) {
  const { supabase } = await authorizedSalon(["owner", "admin"]);
  const originalPaymentId = requiredText(formData, "original_payment_id", "Receipt");
  const amountCents = decimalToCents(requiredText(formData, "amount", "Refund amount"));
  if (amountCents <= 0) throw new Error("Refund must be a positive amount.");
  const reason = requiredText(formData, "reason", "Refund reason");
  const { error } = await supabase.rpc("record_refund", {
    p_original_payment_id: originalPaymentId,
    p_amount: centsToDecimal(amountCents),
    p_idempotency_key: idempotencyKey(formData),
    p_reason: reason
  });
  if (error) throw new Error(error.message);
  revalidatePath("/payments");
  revalidatePath("/transactions");
  revalidatePath("/");
  revalidatePath("/reports");
}

export async function saveCommission(formData: FormData) {
  const { supabase } = await authorizedSalon(["owner", "admin"]);
  const employeeId = requiredText(formData, "employee_id", "Employee");
  const type = requiredText(formData, "type", "Commission type");
  if (type !== "percentage" && type !== "fixed") throw new Error("Invalid commission type.");
  const effectiveFrom = requiredText(formData, "effective_from", "Effective date");
  const percentageBasisPoints = type === "percentage"
    ? decimalToCents(String(formData.get("percentage") ?? ""))
    : null;
  if (percentageBasisPoints !== null && percentageBasisPoints > 10000) {
    throw new Error("Commission percentage cannot exceed 100%.");
  }
  const fixedAmount = type === "fixed"
    ? centsToDecimal(decimalToCents(String(formData.get("fixed_amount") ?? "0")))
    : null;
  const { error } = await supabase.rpc("save_commission_setting", {
    p_employee_id: employeeId,
    p_type: type,
    p_percentage_basis_points: percentageBasisPoints,
    p_fixed_amount: fixedAmount,
    p_effective_from: effectiveFrom
  });
  if (error) throw new Error(error.message);
  revalidatePath("/settings");
  revalidatePath("/transactions");
}
