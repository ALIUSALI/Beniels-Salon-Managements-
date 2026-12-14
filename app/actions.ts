"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { calculateOutstanding, calculatePercentageCommission, calculateSalonShare, centsToDecimal, decimalToCents, getPaymentStatus } from "@/lib/finance/money";

async function authorizedSalon() {
  const supabase = await createClient();
  const { data: { user } } = await supabase.auth.getUser();
  if (!user) redirect("/login");
  const { data: profile } = await supabase.from("profiles").select("salon_id, role").eq("id", user.id).maybeSingle();
  if (!profile?.salon_id) throw new Error("Your account is not linked to a salon.");
  if (profile.role === "employee") throw new Error("Your role cannot change salon records.");
  return { supabase, salonId: profile.salon_id as string, userId: user.id };
}

export async function createEmployee(formData: FormData) {
  const { supabase, salonId } = await authorizedSalon();
  const fullName = String(formData.get("full_name") ?? "").trim();
  if (!fullName) throw new Error("Employee name is required.");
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
}

export async function createService(formData: FormData) {
  const { supabase, salonId } = await authorizedSalon();
  const name = String(formData.get("name") ?? "").trim();
  if (!name) throw new Error("Service name is required.");
  const cataloguePrice = String(formData.get("catalogue_price") ?? "").trim();
  const { error } = await supabase.from("services").insert({
    salon_id: salonId, name,
    description: String(formData.get("description") ?? "").trim() || null,
    catalogue_price: cataloguePrice || null,
    is_active: true
  });
  if (error) throw new Error(error.message);
  revalidatePath("/services");
}

export async function recordAttendance(formData: FormData) {
  const { supabase, salonId, userId } = await authorizedSalon();
  const employeeId = String(formData.get("employee_id") ?? "");
  const attendanceDate = String(formData.get("attendance_date") ?? "");
  if (!employeeId || !attendanceDate) throw new Error("Employee and date are required.");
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
  const { supabase, salonId, userId } = await authorizedSalon();
  const employeeId = String(formData.get("employee_id") ?? "");
  const serviceId = String(formData.get("service_id") ?? "");
  if (!employeeId || !serviceId) throw new Error("Employee and service are required.");
  const [employeeResult, serviceResult] = await Promise.all([
    supabase.from("employees").select("id").eq("id", employeeId).single(),
    supabase.from("services").select("id,name,catalogue_price").eq("id", serviceId).single()
  ]);
  if (employeeResult.error || serviceResult.error) throw new Error("Selected employee or service could not be found.");

  const chargedCents = decimalToCents(String(formData.get("amount_charged") ?? "0"));
  const discountCents = decimalToCents(String(formData.get("discount") ?? "0"));
  const paidCents = decimalToCents(String(formData.get("amount_paid") ?? "0"));
  if (discountCents > chargedCents) throw new Error("Discount cannot exceed the amount charged.");
  const netChargedCents = chargedCents - discountCents;
  if (paidCents > netChargedCents) throw new Error("Amount paid cannot exceed the net amount charged.");

  const commissionResult = await supabase.from("commission_settings")
    .select("type,percentage_basis_points,fixed_amount").eq("employee_id", employeeId)
    .lte("effective_from", new Date().toISOString().slice(0, 10))
    .or("effective_to.is.null,effective_to.gte." + new Date().toISOString().slice(0, 10))
    .order("effective_from", { ascending: false }).limit(1).maybeSingle();
  let commissionCents = 0;
  let commissionRate: number | null = null;
  if (!commissionResult.error && commissionResult.data) {
    if (commissionResult.data.type === "percentage") {
      commissionRate = Number(commissionResult.data.percentage_basis_points);
      commissionCents = calculatePercentageCommission(netChargedCents, commissionRate);
    } else {
      commissionCents = decimalToCents(String(commissionResult.data.fixed_amount));
    }
  }
  commissionCents = Math.min(commissionCents, netChargedCents);
  const outstandingCents = calculateOutstanding(netChargedCents, paidCents);
  const reference = `SVC-${Date.now()}-${crypto.randomUUID().slice(0, 6).toUpperCase()}`;
  const { data: transaction, error } = await supabase.from("service_transactions").insert({
    salon_id: salonId, transaction_reference: reference, employee_id: employeeId,
    amount_charged: centsToDecimal(netChargedCents), discount: centsToDecimal(discountCents),
    amount_paid: centsToDecimal(paidCents), outstanding_balance: centsToDecimal(outstandingCents),
    payment_status: getPaymentStatus(netChargedCents, paidCents),
    commission_rate_basis_points: commissionRate, commission_amount: centsToDecimal(commissionCents),
    salon_share: centsToDecimal(calculateSalonShare(netChargedCents, commissionCents)), created_by: userId
  }).select("id").single();
  if (error) throw new Error(error.message);
  const { error: itemError } = await supabase.from("transaction_items").insert({
    transaction_id: transaction.id, service_id: serviceId, service_name: serviceResult.data.name,
    catalogue_price: serviceResult.data.catalogue_price,
    original_price: centsToDecimal(chargedCents), discount: centsToDecimal(discountCents),
    amount_charged: centsToDecimal(netChargedCents)
  });
  if (itemError) throw new Error(itemError.message);
  revalidatePath("/transactions");
  revalidatePath("/payments");
  revalidatePath("/");
}

export async function recordPayment(formData: FormData) {
  const { supabase } = await authorizedSalon();
  const transactionId = String(formData.get("transaction_id") ?? "");
  const amountCents = decimalToCents(String(formData.get("amount") ?? "0"));
  if (!transactionId || amountCents <= 0) throw new Error("Transaction and a positive amount are required.");
  const { error } = await supabase.rpc("record_payment", {
    p_transaction_id: transactionId,
    p_amount: centsToDecimal(amountCents),
    p_payment_method: String(formData.get("payment_method") ?? "Cash"),
    p_payment_reference: `PAY-${Date.now()}-${crypto.randomUUID().slice(0, 6).toUpperCase()}`,
    p_notes: String(formData.get("notes") ?? "").trim() || null
  });
  if (error) throw new Error(error.message);
  revalidatePath("/payments");
  revalidatePath("/transactions");
  revalidatePath("/");
}

export async function saveCommission(formData: FormData) {
  const { supabase, salonId } = await authorizedSalon();
  const employeeId = String(formData.get("employee_id") ?? "");
  if (!employeeId) throw new Error("Employee is required.");
  const type = String(formData.get("type") ?? "percentage");
  const { error } = await supabase.from("commission_settings").insert({
    salon_id: salonId, employee_id: employeeId, type, basis: "amount_charged",
    percentage_basis_points: type === "percentage" ? Math.round(Number(formData.get("percentage") ?? 0) * 100) : null,
    fixed_amount: type === "fixed" ? String(formData.get("fixed_amount") ?? "0") : null,
    effective_from: String(formData.get("effective_from") ?? new Date().toISOString().slice(0, 10))
  });
  if (error) throw new Error(error.message);
  revalidatePath("/settings");
  revalidatePath("/transactions");
}
