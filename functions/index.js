/* eslint-disable max-len */
const { onCall, HttpsError, onRequest } = require("firebase-functions/v2/https");
const { onSchedule } = require("firebase-functions/v2/scheduler");
const {
  onDocumentCreated,
  onDocumentUpdated,
  onDocumentWritten,
} = require("firebase-functions/v2/firestore");
const { defineSecret } = require("firebase-functions/params");
const admin = require("firebase-admin");
const axios = require("axios");
const crypto = require("crypto");

admin.initializeApp();

// Secrets stored in Google Cloud Secret Manager
const MSG91_AUTH_KEY = defineSecret("MSG91_AUTH_KEY");
const MSG91_TEMPLATE_ID = defineSecret("MSG91_TEMPLATE_ID");
const MSG91_EMERGENCY_TEMPLATE_ID = defineSecret("MSG91_EMERGENCY_TEMPLATE_ID");

// Razorpay secrets (new)
const RAZORPAY_KEY_ID = defineSecret("RAZORPAY_KEY_ID");
const RAZORPAY_KEY_SECRET = defineSecret("RAZORPAY_KEY_SECRET");
const RAZORPAY_WEBHOOK_SECRET = defineSecret("RAZORPAY_WEBHOOK_SECRET");

// Common region for all functions
const REGION = "asia-south1";
const RUNTIME_OPTS = {
  region: REGION,
  secrets: [MSG91_AUTH_KEY, MSG91_TEMPLATE_ID],
};

// ═════════════════════════════════════════════════════════════════════
// ROLE CUSTOM-CLAIM SYNC (existing — unchanged)
// ═════════════════════════════════════════════════════════════════════

exports.onUserCreated = onDocumentCreated(
    { document: "users/{uid}", region: REGION },
    async (event) => {
      const uid = event.params.uid;
      const data = event.data?.data() || {};
      const role = data.role || "patient";

      try {
        await admin.auth().setCustomUserClaims(uid, { role });
        console.log(`Set role=${role} for new user ${uid}`);
      } catch (error) {
        console.error(`Failed to set role for ${uid}:`, error);
      }
    });

exports.onUserUpdated = onDocumentUpdated(
    { document: "users/{uid}", region: REGION },
    async (event) => {
      const uid = event.params.uid;
      const before = event.data?.before.data() || {};
      const after = event.data?.after.data() || {};

      if (before.role === after.role) return;

      try {
        await admin.auth().setCustomUserClaims(uid, {
          role: after.role || "patient",
        });
        console.log(`Updated role to ${after.role} for user ${uid}`);
      } catch (error) {
        console.error(`Failed to update role for ${uid}:`, error);
      }
    });


// ═════════════════════════════════════════════════════════════════════
// FIND CARE — PUBLIC CLINIC DOCTOR PROFILES
// ═════════════════════════════════════════════════════════════════════

const DOCTOR_PROFILE_COLLECTION = "clinicDoctorProfiles";

/**
 * Publishes only the fields patients are allowed to see.
 *
 * Private fields such as email, phone number and date of birth
 * are deliberately excluded.
 */
async function syncClinicDoctorProfile(doctorDocId, doctorData) {
  const db = admin.firestore();
  const profileRef = db
      .collection(DOCTOR_PROFILE_COLLECTION)
      .doc(doctorDocId);

  const role = String(doctorData.role || "").toLowerCase();
  const clinicId = String(doctorData.clinicId || "").trim();
  const doctorName = String(doctorData.name || "").trim();

  const eligible =
      role === "doctor" &&
      doctorData.active === true &&
      doctorData.canPractise === true &&
      doctorData.isDoctor === true &&
      clinicId.length > 0 &&
      doctorName.length > 0;

  if (!eligible) {
    await profileRef.delete();
    return false;
  }

  const clinicSnap = await db
      .collection("clinics")
      .doc(clinicId)
      .get();

  if (!clinicSnap.exists) {
    await profileRef.delete();
    return false;
  }

  const clinic = clinicSnap.data() || {};

  // Legacy clinic records without a type are treated as clinics.
  // Labs and explicitly inactive clinics are never discoverable.
  if (
    String(clinic.type || "clinic").toLowerCase() === "lab" ||
    clinic.active === false
  ) {
    await profileRef.delete();
    return false;
  }

  await profileRef.set({
    doctorDocId,
    doctorName,
    specialization: String(doctorData.specialization || ""),
    photoUrl: String(doctorData.photoUrl || ""),
    clinicId,
    clinicName: String(
        clinic.displayName || clinic.name || "",
    ),
    active: true,
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  }, {merge: true});

  return true;
}

/**
 * Synchronises all doctor profiles belonging to a clinic.
 * Called when clinic details or activation status change.
 */
async function syncClinicDoctorProfiles(clinicId, clinicExists, clinicData) {
  const db = admin.firestore();

  const isDiscoverable =
      clinicExists &&
      String(clinicData?.type || "clinic").toLowerCase() !== "lab" &&
      clinicData?.active !== false;

  if (!isDiscoverable) {
    const profiles = await db
        .collection(DOCTOR_PROFILE_COLLECTION)
        .where("clinicId", "==", clinicId)
        .get();

    // Keep batches below Firestore's 500-write limit.
    for (let i = 0; i < profiles.docs.length; i += 450) {
      const batch = db.batch();

      profiles.docs.slice(i, i + 450).forEach((doc) => {
        batch.delete(doc.ref);
      });

      await batch.commit();
    }

    return;
  }

  const doctors = await db
      .collection("users")
      .where("clinicId", "==", clinicId)
      .get();

  for (const doctorDoc of doctors.docs) {
    await syncClinicDoctorProfile(
        doctorDoc.id,
        doctorDoc.data(),
    );
  }
}

/**
 * Whenever a user record changes, refresh that user's public profile.
 * This also removes the profile if the user is no longer an eligible doctor.
 */
exports.syncClinicDoctorProfile = onDocumentWritten(
    {
      document: "users/{uid}",
      region: REGION,
    },
    async (event) => {
      const after = event.data?.after;

      if (!after?.exists) {
        await admin.firestore()
            .collection(DOCTOR_PROFILE_COLLECTION)
            .doc(event.params.uid)
            .delete();
        return;
      }

      await syncClinicDoctorProfile(
          event.params.uid,
          after.data() || {},
      );
    },
);

/**
 * Whenever a clinic changes, refresh its doctor profiles.
 * Deactivating a clinic or changing it to a lab removes its profiles.
 */
exports.syncClinicDoctorProfiles = onDocumentWritten(
    {
      document: "clinics/{clinicId}",
      region: REGION,
    },
    async (event) => {
      const after = event.data?.after;

      await syncClinicDoctorProfiles(
          event.params.clinicId,
          Boolean(after?.exists),
          after?.data() || {},
      );
    },
);

/**
 * One-time administrator-only rebuild of public doctor profiles.
 * Run after deploying the profile triggers to populate existing doctors.
 */
exports.backfillClinicDoctorProfiles = onCall(
    {region: REGION},
    async (request) => {
      if (!request.auth) {
        throw new HttpsError(
            "unauthenticated",
            "Sign in as a STAT administrator.",
        );
      }

      const db = admin.firestore();

      const callerSnap = await db
          .collection("users")
          .doc(request.auth.uid)
          .get();

      if (
        !callerSnap.exists ||
        callerSnap.data()?.role !== "admin"
      ) {
        throw new HttpsError(
            "permission-denied",
            "Only STAT administrators can rebuild doctor profiles.",
        );
      }

      // Clear existing projections before rebuilding them.
      const existingProfiles = await db
          .collection(DOCTOR_PROFILE_COLLECTION)
          .get();

      for (let i = 0; i < existingProfiles.docs.length; i += 450) {
        const batch = db.batch();

        existingProfiles.docs.slice(i, i + 450).forEach((doc) => {
          batch.delete(doc.ref);
        });

        await batch.commit();
      }

      const doctors = await db
          .collection("users")
          .where("role", "==", "doctor")
          .get();

      let published = 0;
      let skipped = 0;

      for (const doctorDoc of doctors.docs) {
        const result = await syncClinicDoctorProfile(
            doctorDoc.id,
            doctorDoc.data(),
        );

        if (result) {
          published++;
        } else {
          skipped++;
        }
      }

      console.log(
          `Doctor profile backfill: ${published} published, ` +
          `${skipped} skipped.`,
      );

      return {
        success: true,
        published,
        skipped,
      };
    },
);


exports.backfillRoles = onRequest(
    { region: REGION, invoker: "public", cors: true },
    async (req, res) => {
      try {
        const usersSnap = await admin.firestore().collection("users").get();
        let updated = 0;
        let skipped = 0;

        for (const doc of usersSnap.docs) {
          const role = doc.data().role || "patient";
          try {
            await admin.auth().setCustomUserClaims(doc.id, { role });
            updated++;
          } catch (e) {
            skipped++;
            console.error(`Skipped ${doc.id}:`, e.message);
          }
        }

        res.status(200).send(
            `Backfilled ${updated} users. Skipped ${skipped}.`,
        );
      } catch (error) {
        console.error("Backfill error:", error);
        res.status(500).send(`Error: ${error.message}`);
      }
    });

// ═════════════════════════════════════════════════════════════════════
// SCHEDULED CONFIRMATIONS (existing — unchanged)
// ═════════════════════════════════════════════════════════════════════

exports.requestVisitConfirmations = onSchedule(
    {
      schedule: "every 60 minutes",
      timeZone: "Asia/Kolkata",
      region: REGION,
    },
    async () => {
      const now = new Date();
      const lower = new Date(now.getTime() + 24 * 3600 * 1000);
      const upper = new Date(now.getTime() + 25 * 3600 * 1000);

      const snap = await admin.firestore()
          .collection("appointments")
          .where("status", "==", "booked")
          .where("confirmationRequested", "==", false)
          .where("slot", ">=", admin.firestore.Timestamp.fromDate(lower))
          .where("slot", "<", admin.firestore.Timestamp.fromDate(upper))
          .get();

      const batch = admin.firestore().batch();
      snap.forEach((doc) => {
        batch.update(doc.ref, {confirmationRequested: true});
      });
      await batch.commit();
      console.log(`Marked ${snap.size} appointments for confirmation`);
    });

// ═════════════════════════════════════════════════════════════════════
// OTP / MFA (MSG91) (existing — unchanged)
// ═════════════════════════════════════════════════════════════════════

exports.sendOtp = onCall(RUNTIME_OPTS, async (request) => {
  const context = request;
  if (!context.auth) {
    throw new HttpsError(
        "unauthenticated",
        "User must be logged in to enroll MFA.",
    );
  }

  const {phoneNumber} = request.data;

  if (!phoneNumber || !phoneNumber.startsWith("+91")) {
    throw new HttpsError(
        "invalid-argument",
        "A valid Indian phone number (+91) is required.",
    );
  }

  const rateLimitRef = admin
      .firestore()
      .collection("otpRateLimits")
      .doc(phoneNumber.replace("+", ""));

  const now = Date.now();
  const windowStart = now - 3600000;

  const rateLimitDoc = await rateLimitRef.get();
  let requests = rateLimitDoc.exists ? rateLimitDoc.data().requests : [];
  requests = requests.filter((ts) => ts > windowStart);

  if (requests.length >= 5) {
    throw new HttpsError(
        "resource-exhausted",
        "Too many OTP requests. Please try again later.",
    );
  }

  requests.push(now);
  await rateLimitRef.set({
    requests,
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  const mobile = phoneNumber.replace("+", "");
  const url =
    "https://control.msg91.com/api/v5/otp" +
    `?template_id=${MSG91_TEMPLATE_ID.value()}` +
    `&mobile=${mobile}&otp_length=6&otp_expiry=10`;

  try {
    await axios.post(
        url,
        {},
        {
          headers: {
            authkey: MSG91_AUTH_KEY.value(),
            "Content-Type": "application/json",
          },
        },
    );

    const verificationId = `msg91_${phoneNumber}_${now}`;
    await admin
        .firestore()
        .collection("otpSessions")
        .doc(verificationId)
        .set({
          phoneNumber,
          createdAt: admin.firestore.FieldValue.serverTimestamp(),
          expiresAt: new Date(now + 600000),
          userId: context.auth.uid,
        });

    return {success: true, verificationId};
  } catch (error) {
    console.error(
        "MSG91 Send OTP error:",
        error.response?.data || error.message,
    );
    throw new HttpsError(
        "internal",
        "Failed to send OTP. Please try again.",
    );
  }
});

exports.sendOtpForMfa = onCall(RUNTIME_OPTS, async (request) => {
  const {phoneNumber, session} = request.data;

  if (!phoneNumber || !phoneNumber.startsWith("+91")) {
    throw new HttpsError(
        "invalid-argument",
        "A valid Indian phone number is required.",
    );
  }

  const mobile = phoneNumber.replace("+", "");
  const url =
    "https://control.msg91.com/api/v5/otp" +
    `?template_id=${MSG91_TEMPLATE_ID.value()}` +
    `&mobile=${mobile}&otp_length=6&otp_expiry=10`;

  try {
    await axios.post(
        url,
        {},
        {
          headers: {
            authkey: MSG91_AUTH_KEY.value(),
            "Content-Type": "application/json",
          },
        },
    );

    const verificationId = `mfa_${phoneNumber}_${Date.now()}`;
    await admin
        .firestore()
        .collection("otpSessions")
        .doc(verificationId)
        .set({
          phoneNumber,
          mfaSession: session,
          createdAt: admin.firestore.FieldValue.serverTimestamp(),
          expiresAt: new Date(Date.now() + 600000),
        });

    return {success: true, verificationId};
  } catch (error) {
    console.error(
        "MSG91 MFA Send error:",
        error.response?.data || error.message,
    );
    throw new HttpsError("internal", "Failed to send OTP.");
  }
});

exports.verifyOtp = onCall(RUNTIME_OPTS, async (request) => {
  const {phoneNumber, code} = request.data;

  const mobile = phoneNumber.replace("+", "");
  const url =
    "https://control.msg91.com/api/v5/otp/verify" +
    `?mobile=${mobile}&otp=${code}`;

  try {
    const response = await axios.get(url, {
      headers: {authkey: MSG91_AUTH_KEY.value()},
    });

    if (response.data.type === "success") {
      const verificationId =
        `msg91_verified_${phoneNumber}_${Date.now()}`;

      await admin.firestore().collection("auditLogs").add({
        action: "mfa_verification",
        phoneNumber: phoneNumber.replace(
            /(\+\d{2})\d+(\d{4})/, "$1****$2"),
        timestamp: admin.firestore.FieldValue.serverTimestamp(),
        success: true,
      });

      return {verified: true, verificationId};
    }

    await admin.firestore().collection("auditLogs").add({
      action: "mfa_verification",
      phoneNumber: phoneNumber.replace(
          /(\+\d{2})\d+(\d{4})/, "$1****$2"),
      timestamp: admin.firestore.FieldValue.serverTimestamp(),
      success: false,
    });

    return {verified: false};
  } catch (error) {
    console.error(
        "MSG91 Verify error:",
        error.response?.data || error.message,
    );
    return {verified: false};
  }
});

// ═════════════════════════════════════════════════════════════════════
// ONE-TIME BACKFILLS & MIGRATIONS (existing — unchanged)
// ═════════════════════════════════════════════════════════════════════

exports.backfillClinicTypes = onRequest(
    { region: REGION, invoker: "public", cors: true },
    async (req, res) => {
      try {
        const snap = await admin.firestore().collection("clinics").get();
        let updated = 0;
        let skipped = 0;

        for (const doc of snap.docs) {
          const data = doc.data();
          if (data.type) {
            skipped++;
            continue;
          }
          await doc.ref.update({ type: "clinic" });
          updated++;
        }

        res.status(200).send(
            `Backfilled ${updated} clinics. Skipped ${skipped}.`,
        );
      } catch (error) {
        console.error("backfillClinicTypes error:", error);
        res.status(500).send(`Error: ${error.message}`);
      }
    });

exports.migrateLabsToClinics = onRequest(
    { region: REGION, invoker: "public", cors: true },
    async (req, res) => {
      try {
        const labsSnap = await admin.firestore().collection("labs").get();
        let migrated = 0;
        let linksCreated = 0;
        let skipped = 0;

        for (const labDoc of labsSnap.docs) {
          const labId = labDoc.id;
          const labData = labDoc.data();

          const alreadyMigrated =
              await admin.firestore().collection("clinics").doc(labId).get();
          if (alreadyMigrated.exists &&
              alreadyMigrated.data()?.type === "lab") {
            skipped++;
            continue;
          }

          await admin.firestore().collection("clinics").doc(labId).set({
            "type": "lab",
            "name": labData.name ?? "Unnamed Lab",
            "clinicCode": labData.clinicCode ?? "",
            "ownerEmail": labData.ownerEmail ?? labData.email ?? "",
            "address": labData.address ?? "",
            "phone": labData.phone ?? "",
            "active": labData.active !== false,
            "createdAt": labData.createdAt ?? admin.firestore.FieldValue.serverTimestamp(),
            "migratedFromLabsCollection": true,
          }, { merge: true });
          migrated++;

          const referringClinicId = labData.clinicId;
          if (referringClinicId) {
            const clinicDoc = await admin.firestore()
                .collection("clinics").doc(referringClinicId).get();
            const clinicName = clinicDoc.data()?.name ?? "Clinic";

            const linkBase = {
              "clinicId": referringClinicId,
              "clinicName": clinicName,
              "labClinicId": labId,
              "labName": labData.name ?? "Lab",
              "linkedAt": admin.firestore.FieldValue.serverTimestamp(),
              "linkedByAdminUid": "migration",
              "active": true,
            };

            await admin.firestore()
                .collection("clinics").doc(referringClinicId)
                .collection("linkedLabs").doc(labId)
                .set(linkBase, { merge: true });

            await admin.firestore()
                .collection("clinics").doc(labId)
                .collection("linkedClinics").doc(referringClinicId)
                .set(linkBase, { merge: true });

            linksCreated++;
          }
        }

        res.status(200).send(
            `Migrated ${migrated} labs. Created ${linksCreated} links. Skipped ${skipped}.`,
        );
      } catch (error) {
        console.error("migrateLabsToClinics error:", error);
        res.status(500).send(`Error: ${error.message}`);
      }
    });

exports.backfillLabOrdersFields = onRequest(
    { region: REGION, invoker: "public", cors: true },
    async (req, res) => {
      try {
        const snap = await admin.firestore().collection("labOrders").get();
        let updated = 0;
        let skipped = 0;

        for (const doc of snap.docs) {
          const data = doc.data();

          if (data.referringClinicId && data.labClinicId) {
            skipped++;
            continue;
          }

          const update = {};

          if (!data.referringClinicId && data.clinicId) {
            update.referringClinicId = data.clinicId;
          }

          if (!data.labClinicId && data.labId) {
            update.labClinicId = data.labId;
          }

          if (data.deptId === undefined) {
            update.deptId = null;
          }

          if (Object.keys(update).length === 0) {
            skipped++;
            continue;
          }

          await doc.ref.update(update);
          updated++;
        }

        res.status(200).send(
            `Backfilled ${updated} lab orders. Skipped ${skipped}.`,
        );
      } catch (error) {
        console.error("backfillLabOrdersFields error:", error);
        res.status(500).send(`Error: ${error.message}`);
      }
    });

// ═════════════════════════════════════════════════════════════════════
// CHEMIST USER CREATION (existing — unchanged)
// ═════════════════════════════════════════════════════════════════════

exports.createChemistUser = onCall(
    { region: REGION },
    async (request) => {
      if (!request.auth) {
        throw new HttpsError(
            "unauthenticated",
            "Sign in as an admin to send invites.",
        );
      }

      const callerSnap = await admin.firestore()
          .collection("users")
          .doc(request.auth.uid)
          .get();

      if (!callerSnap.exists || callerSnap.data().role !== "admin") {
        throw new HttpsError(
            "permission-denied",
            "Only STAT admins can invite chemists.",
        );
      }

      const {
        email,
        name = "",
        phone = "",
        chemistDocId,
      } = request.data || {};

      if (!email || !email.includes("@")) {
        throw new HttpsError(
            "invalid-argument",
            "A valid email is required.",
        );
      }
      if (!chemistDocId) {
        throw new HttpsError(
            "invalid-argument",
            "chemistDocId is required.",
        );
      }

      const chemistRef = admin.firestore()
          .collection("chemists").doc(chemistDocId);
      const chemistSnap = await chemistRef.get();
      if (!chemistSnap.exists) {
        throw new HttpsError(
            "not-found",
            "Chemist record not found. Save the chemist first.",
        );
      }

      const normalizedEmail = email.trim().toLowerCase();

      let uid;
      let created = false;
      try {
        const userRecord = await admin.auth().createUser({
          email: normalizedEmail,
          password: crypto.randomBytes(24).toString("base64"),
          emailVerified: false,
          disabled: false,
        });
        uid = userRecord.uid;
        created = true;
      } catch (err) {
        if (err.code === "auth/email-already-exists") {
          const existing = await admin.auth()
              .getUserByEmail(normalizedEmail);
          uid = existing.uid;
        } else {
          console.error("createUser failed:", err);
          throw new HttpsError(
              "internal",
              `Failed to create user: ${err.message}`,
          );
        }
      }

      await admin.firestore().collection("users").doc(uid).set({
        name: name || "Chemist",
        email: normalizedEmail,
        phone: phone,
        role: "chemist",
        linkedChemistDocId: chemistDocId,
        orgType: "pharmacy",
        active: true,
        mustChangePassword: false,
        createdByUid: request.auth.uid,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      }, { merge: true });

      let resetLink = null;
      try {
        resetLink = await admin.auth()
            .generatePasswordResetLink(normalizedEmail);
      } catch (err) {
        console.warn("generatePasswordResetLink failed:", err);
      }

      await chemistRef.update({
        linkedUserUid: uid,
        inviteStatus: "sent",
        inviteSentAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });

      return {
        success: true,
        uid,
        created,
        resetLink,
      };
    });

// ═════════════════════════════════════════════════════════════════════
// PILL REMINDERS — missed-dose escalation (existing — unchanged)
// ═════════════════════════════════════════════════════════════════════

exports.escalateMissedDoses = onSchedule(
    {
      schedule: "every 5 minutes",
      timeZone: "Asia/Kolkata",
      region: REGION,
    },
    async () => {
      const db = admin.firestore();
      const now = admin.firestore.Timestamp.now();

      const missed = await db
          .collection("pillDoses")
          .where("status", "==", "pending")
          .where("graceUntil", "<=", now)
          .limit(200)
          .get();

      if (missed.empty) return;

      let escalated = 0;
      let noContact = 0;

      for (const dose of missed.docs) {
        const d = dose.data();
        try {
          await dose.ref.update({
            status: "missed",
            escalatedAt: admin.firestore.FieldValue.serverTimestamp(),
          });

          const contacts = await db
              .collection("emergencyContacts")
              .where("patientDocId", "==", d.patientDocId)
              .where("active", "==", true)
              .where("smsOptIn", "==", true)
              .limit(1)
              .get();

          if (contacts.empty) {
            noContact++;
            continue;
          }

          const contact = contacts.docs[0].data();

          const scheduleSnap = await db
              .collection("pillSchedules")
              .doc(d.scheduleId)
              .get();
          const s = scheduleSnap.data() || {};

          const patientSnap = await db
              .collection("patients")
              .doc(d.patientDocId)
              .get();
          const patientName =
              patientSnap.data()?.fullName || "The patient";

          const scheduledTime = d.scheduledAt
              .toDate()
              .toLocaleTimeString("en-IN", {
                timeZone: "Asia/Kolkata",
                hour: "numeric",
                minute: "2-digit",
              });

          await db.collection("emergencyNotifications").add({
            type: "missed_dose",
            doseId: dose.id,
            scheduleId: d.scheduleId,
            patientDocId: d.patientDocId,
            patientAuthUid: d.patientAuthUid,
            patientName,
            contactName: contact.name || "",
            contactPhone: contact.phone || "",
            templateVars: {
              var1: patientName,
              var2: `${s.medicationName || "medication"} ${s.dose || ""}`.trim(),
              var3: scheduledTime,
            },
            status: "pending",
            createdAt: admin.firestore.FieldValue.serverTimestamp(),
          });

          await dose.ref.update({
            "escalation.notifiedAt":
                admin.firestore.FieldValue.serverTimestamp(),
            "escalation.notifiedVia": "sms",
            "escalation.emergencyContactId": contacts.docs[0].id,
          });

          escalated++;
        } catch (e) {
          console.error(`escalateMissedDoses: dose ${dose.id} failed:`, e);
        }
      }

      console.log(
          `escalateMissedDoses: ${escalated} escalated, ` +
          `${noContact} skipped (no contact)`,
      );
    },
);

// ═════════════════════════════════════════════════════════════════════
// PILL REMINDERS — emergency SMS sender (existing — unchanged)
// ═════════════════════════════════════════════════════════════════════

exports.sendEmergencySms = onSchedule(
    {
      schedule: "every 1 minutes",
      timeZone: "Asia/Kolkata",
      region: REGION,
      secrets: [MSG91_AUTH_KEY, MSG91_EMERGENCY_TEMPLATE_ID],
    },
    async () => {
      const db = admin.firestore();
      const pending = await db
          .collection("emergencyNotifications")
          .where("status", "==", "pending")
          .limit(50)
          .get();

      if (pending.empty) return;

      for (const notif of pending.docs) {
        const n = notif.data();
        const phone = (n.contactPhone || "").replace(/[^\d]/g, "");
        if (phone.length < 10) {
          await notif.ref.update({
            status: "failed",
            error: "Invalid phone number",
            failedAt: admin.firestore.FieldValue.serverTimestamp(),
          });
          continue;
        }

        try {
          const url = "https://control.msg91.com/api/v5/flow/";
          const body = {
            template_id: MSG91_EMERGENCY_TEMPLATE_ID.value(),
            short_url: "0",
            realTimeResponse: "1",
            recipients: [
              {
                mobiles: `91${phone}`,
                var1: n.templateVars?.var1 ?? "",
                var2: n.templateVars?.var2 ?? "",
                var3: n.templateVars?.var3 ?? "",
              },
            ],
          };

          const resp = await axios.post(url, body, {
            headers: {
              authkey: MSG91_AUTH_KEY.value(),
              "Content-Type": "application/json",
            },
            timeout: 15000,
          });

          if (resp.status >= 200 && resp.status < 300) {
            await notif.ref.update({
              status: "sent",
              sentAt: admin.firestore.FieldValue.serverTimestamp(),
              providerResponse: resp.data,
            });
          } else {
            throw new Error(`MSG91 returned ${resp.status}`);
          }
        } catch (err) {
          const attempts = (n.attempts || 0) + 1;
          console.error(
              `sendEmergencySms: ${notif.id} attempt ${attempts} failed:`,
              err.response?.data || err.message,
          );

          if (attempts >= 3) {
            await notif.ref.update({
              status: "failed",
              attempts,
              error: JSON.stringify(
                  err.response?.data || err.message,
              ).slice(0, 500),
              failedAt: admin.firestore.FieldValue.serverTimestamp(),
            });
          } else {
            await notif.ref.update({
              attempts,
              lastError: String(
                  err.response?.data?.message || err.message,
              ).slice(0, 500),
            });
          }
        }
      }
    },
);

// ═════════════════════════════════════════════════════════════════════
// PILL GUARD — device event handler (existing — unchanged)
// ═════════════════════════════════════════════════════════════════════

exports.handlePillDeviceEvent = onDocumentCreated(
    { document: "pillDeviceEvents/{eventId}", region: REGION },
    async (event) => {
      const db = admin.firestore();
      const eventSnap = event.data;
      if (!eventSnap) return;

      const e = eventSnap.data();
      if (e.eventType !== "dispensed") return;

      const patientDocId = e.patientDocId;
      if (!patientDocId) {
        console.warn(`Device event ${event.params.eventId} has no patientDocId`);
        return;
      }

      const occurredAt = e.occurredAt?.toDate() || new Date();
      const low = new Date(occurredAt.getTime() - 10 * 60 * 1000);
      const high = new Date(occurredAt.getTime() + 10 * 60 * 1000);

      const doses = await db
          .collection("pillDoses")
          .where("patientDocId", "==", patientDocId)
          .where("status", "==", "pending")
          .where("scheduledAt", ">=", admin.firestore.Timestamp.fromDate(low))
          .where("scheduledAt", "<=", admin.firestore.Timestamp.fromDate(high))
          .orderBy("scheduledAt")
          .limit(1)
          .get();

      if (doses.empty) {
        console.warn(
            `Pill device event ${event.params.eventId}: no matching dose ` +
            `within ±10 min for patient ${patientDocId}`,
        );
        await eventSnap.ref.update({
          matchedDoseId: null,
          matchedAt: admin.firestore.FieldValue.serverTimestamp(),
          matchResult: "no_match",
        });
        return;
      }

      const doseRef = doses.docs[0].ref;
      await doseRef.update({
        status: "taken",
        confirmedBy: "device",
        confirmedAt: e.occurredAt || admin.firestore.FieldValue.serverTimestamp(),
        deviceEventId: event.params.eventId,
      });

      await eventSnap.ref.update({
        matchedDoseId: doses.docs[0].id,
        matchedAt: admin.firestore.FieldValue.serverTimestamp(),
        matchResult: "matched",
      });

      console.log(
          `Pill device event ${event.params.eventId} → dose ` +
          `${doses.docs[0].id} marked taken`,
      );
    },
);

// ═════════════════════════════════════════════════════════════════════
// PILL GUARD — HTTP gateway (existing — unchanged)
// ═════════════════════════════════════════════════════════════════════

const PILL_DEVICE_SHARED_KEY =
    defineSecret("PILL_DEVICE_SHARED_KEY");

exports.pillDeviceGateway = onRequest(
    {
      region: REGION,
      invoker: "public",
      cors: true,
      secrets: [PILL_DEVICE_SHARED_KEY],
    },
    async (req, res) => {
      if (req.method !== "POST") {
        res.status(405).send("Method not allowed");
        return;
      }

      const providedKey =
          req.headers["x-device-key"] || req.body?.deviceKey;
      if (providedKey !== PILL_DEVICE_SHARED_KEY.value()) {
        res.status(401).send("Unauthorized");
        return;
      }

      const {
        deviceId,
        patientDocId,
        patientAuthUid,
        eventType,
        occurredAt,
        compartmentId,
      } = req.body || {};

      if (!deviceId || !patientDocId || !eventType) {
        res.status(400).send("Missing required fields");
        return;
      }

      try {
        await admin.firestore().collection("pillDeviceEvents").add({
          deviceId,
          patientDocId,
          patientAuthUid: patientAuthUid || null,
          eventType,
          compartmentId: compartmentId || null,
          occurredAt: occurredAt
              ? admin.firestore.Timestamp.fromDate(new Date(occurredAt))
              : admin.firestore.FieldValue.serverTimestamp(),
          receivedAt: admin.firestore.FieldValue.serverTimestamp(),
          source: "http_gateway",
        });
        res.status(200).json({ success: true });
      } catch (err) {
        console.error("pillDeviceGateway error:", err);
        res.status(500).json({ success: false, error: err.message });
      }
    },
);


/* =====================================================================
   RAZORPAY PAYMENTS — STAT / DoctoGP

   Subscription pricing:
   - subscriptionPricing is the single source of truth.
   - Clinics, labs and chemists use canonical subscription documents:
       subscriptions/{entityType}__{entityId}
   - A subscription is activated or renewed only by a verified webhook.
   - Price changes in the master catalogue apply to the next payment.
   - Existing paid periods are never shortened or repriced.

   Other payment flows:
   - Lab test orders: Razorpay.
   - Advertisement campaigns: Razorpay, price from ads/{adId}.planAmount.
   - Medicine orders: existing UPI + chemist verification.
   - Pill Guard: not enabled.
   ===================================================================== */

const PAYMENT_CURRENCY = "INR";
const SESSION_TTL_MS = 15 * 60 * 1000;

const PAYMENT_FLOWS = {
  "clinic-subscription": {
    entityType: "clinic",
    entityCollection: "clinics",
    kind: "subscription",
  },
  "lab-subscription": {
    entityType: "lab",
    entityCollection: "clinics",
    kind: "subscription",
  },
  "chemist-subscription": {
    entityType: "chemist",
    entityCollection: "chemists",
    kind: "subscription",
  },
  "lab-test-order": {
    entityType: "patient",
    entityCollection: "patients",
    kind: "lab-order",
    referenceCollection: "labOrders",
  },
  "advertisement-carousel": {
    entityType: "advertiser",
    entityCollection: null,
    kind: "advertisement",
    referenceCollection: "ads",
  },
};

const BILLING_CYCLES = {
  monthly: {months: 1, fallbackDays: 30},
  quarterly: {months: 3, fallbackDays: 90},
  halfYearly: {months: 6, fallbackDays: 180},
  yearly: {months: 12, fallbackDays: 365},
};

function paymentHttpsError(code, message) {
  return new HttpsError(code, message);
}

function canonicalPaymentFlow(flow) {
  if (flow === "lab-order") return "lab-test-order";
  if (flow === "ad-carousel") return "advertisement-carousel";

  if (flow === "medicine-order" || flow === "prescription-order") {
    throw paymentHttpsError(
        "failed-precondition",
        "Medicine orders use the existing UPI and chemist-verification workflow.",
    );
  }

  if (flow === "pill-guard-device") {
    throw paymentHttpsError(
        "failed-precondition",
        "Pill Guard device payments are not enabled yet.",
    );
  }

  return flow;
}

function amountToPaise(amount) {
  const n = Number(amount);

  if (!Number.isFinite(n) || n <= 0) {
    throw paymentHttpsError(
        "failed-precondition",
        "The payable amount is invalid or not configured.",
    );
  }

  const paise = Math.round(n * 100);

  if (!Number.isSafeInteger(paise) || paise <= 0) {
    throw paymentHttpsError(
        "failed-precondition",
        "The payable amount is outside the supported range.",
    );
  }

  return paise;
}

function firstPositiveAmount(data, fields) {
  for (const field of fields) {
    const value = Number(data?.[field]);

    if (
      data?.[field] !== undefined &&
      data?.[field] !== null &&
      Number.isFinite(value) &&
      value > 0
    ) {
      return value;
    }
  }

  return null;
}

function getUserLinkedEntityId(user, role) {
  if (role === "clinic") {
    return user.clinicId || user.linkedClinicDocId || null;
  }

  if (role === "lab") {
    return user.linkedLabDocId || user.clinicId || null;
  }

  if (role === "chemist") {
    return user.linkedChemistDocId || null;
  }

  if (role === "patient") {
    return user.linkedPatientDocId || user.patientDocId || null;
  }

  return null;
}

function canonicalSubscriptionId(entityType, entityId) {
  return `${entityType}__${entityId}`;
}

function readTimestampDate(value) {
  if (value?.toDate) return value.toDate();
  if (value instanceof Date) return value;
  return null;
}

function addDays(date, days) {
  return new Date(date.getTime() + days * 24 * 60 * 60 * 1000);
}

async function loadPaymentSession(sessionId, uid) {
  if (
    !sessionId ||
    typeof sessionId !== "string" ||
    !/^[a-f0-9]{64}$/.test(sessionId)
  ) {
    throw paymentHttpsError(
        "invalid-argument",
        "A valid payment session is required.",
    );
  }

  const ref = admin.firestore()
      .collection("paymentSessions")
      .doc(sessionId);

  const snap = await ref.get();

  if (!snap.exists) {
    throw paymentHttpsError("not-found", "Payment session not found.");
  }

  const data = snap.data() || {};

  if (!data.redeemed || data.uid !== uid) {
    throw paymentHttpsError(
        "permission-denied",
        "Payment session does not belong to this signed-in user.",
    );
  }

  if (
    !data.expiresAt?.toMillis ||
    data.expiresAt.toMillis() < Date.now()
  ) {
    throw paymentHttpsError(
        "deadline-exceeded",
        "Payment session expired. Start payment again from STAT.",
    );
  }

  if (!PAYMENT_FLOWS[data.flow]) {
    throw paymentHttpsError(
        "failed-precondition",
        "This payment type is not enabled.",
    );
  }

  return {ref, data};
}

/*
 * Resolve the current master price for a subscription.
 *
 * pricingPlanId is the Firestore document ID in subscriptionPricing.
 * planCode is retained as a fallback for older subscription records.
 *
 * The amount is selected from:
 * pricingOptions.{billingCycle}.amount
 *
 * The duration is selected from:
 * durationDays.{billingCycle}
 */
async function getSubscriptionPrice(subscription) {
  const db = admin.firestore();

  const entityType = String(subscription.entityType || "");
  const billingCycle = String(subscription.billingCycle || "monthly");

  if (!BILLING_CYCLES[billingCycle]) {
    throw paymentHttpsError(
        "failed-precondition",
        "The selected subscription billing cycle is invalid.",
    );
  }

  let planSnap = null;

  if (subscription.pricingPlanId) {
    planSnap = await db.collection("subscriptionPricing")
        .doc(subscription.pricingPlanId)
        .get();
  } else if (subscription.planCode) {
    const planQuery = await db.collection("subscriptionPricing")
        .where("entityType", "==", entityType)
        .where("planCode", "==", subscription.planCode)
        .limit(1)
        .get();

    if (!planQuery.empty) {
      planSnap = planQuery.docs[0];
    }
  }

  if (!planSnap || !planSnap.exists) {
    throw paymentHttpsError(
        "failed-precondition",
        "The selected subscription plan could not be found in the pricing catalogue. Please ask the administrator to assign the plan again.",
    );
  }

  const pricing = planSnap.data() || {};

  if (pricing.entityType !== entityType) {
    throw paymentHttpsError(
        "failed-precondition",
        "The selected pricing plan does not belong to this account type.",
    );
  }

  if (pricing.isActive !== true) {
    throw paymentHttpsError(
        "failed-precondition",
        "This subscription plan is no longer active. Please contact the administrator.",
    );
  }

  const cyclePricing = pricing.pricingOptions?.[billingCycle];

  const amountInr = firstPositiveAmount(cyclePricing, ["amount"]);

  if (!amountInr) {
    throw paymentHttpsError(
        "failed-precondition",
        `Pricing is not configured for the ${billingCycle} billing cycle.`,
    );
  }

  const amountPaise = amountToPaise(amountInr);

  const configuredDays = Number(pricing.durationDays?.[billingCycle]);

  const durationDays =
    Number.isFinite(configuredDays) && configuredDays > 0 ?
      Math.round(configuredDays) :
      BILLING_CYCLES[billingCycle].fallbackDays;

  return {
    pricingPlanId: planSnap.id,
    planCode: pricing.planCode || subscription.planCode || "",
    planName: pricing.planName || pricing.name || "Subscription",
    billingCycle,
    billingMonths: Number(
        cyclePricing.months || BILLING_CYCLES[billingCycle].months,
    ),
    durationDays,
    amountInr: amountPaise / 100,
    amountPaise,
    currency: pricing.currency || PAYMENT_CURRENCY,
    pricing,
  };
}

async function verifyLabOrderOwner(orderData, uid, patientId) {
  const ownerFields = [
    "patientAuthUid",
    "patientUid",
    "createdByUid",
    "uid",
    "userId",
  ];

  if (ownerFields.some((field) => orderData[field] === uid)) {
    return;
  }

  const patientDocId =
    orderData.patientDocId ||
    orderData.patientId ||
    orderData.patient_id ||
    patientId;

  if (patientDocId && patientDocId === patientId) {
    const patientSnap = await admin.firestore()
        .collection("patients")
        .doc(patientDocId)
        .get();

    const patient = patientSnap.data() || {};

    if (
      [
        patient.authUid,
        patient.userUid,
        patient.uid,
        patient.userId,
      ].includes(uid)
    ) {
      return;
    }
  }

  throw paymentHttpsError(
      "permission-denied",
      "You are not authorized to pay for this lab order.",
  );
}

/*
 * Build a trusted payment quote.
 *
 * For subscriptions, the selected plan and billing cycle come from the
 * canonical subscription document, not from the browser.
 *
 * The current master catalogue price is used when the payment is created.
 * Once an order is created, its amount and duration are stored in
 * paymentOrders so later catalogue changes cannot alter that order.
 */
async function buildPaymentQuote(session, uid) {
  const db = admin.firestore();
  const flow = session.flow;
  const cfg = PAYMENT_FLOWS[flow];

  if (cfg.kind === "subscription") {
    const entitySnap = await db.collection(cfg.entityCollection)
        .doc(session.entityId)
        .get();

    if (!entitySnap.exists) {
      throw paymentHttpsError(
          "not-found",
          "The account for this subscription was not found.",
      );
    }

    const entity = entitySnap.data() || {};

    if (flow === "lab-subscription" && entity.type !== "lab") {
      throw paymentHttpsError(
          "failed-precondition",
          "The selected account is not registered as a lab.",
      );
    }

    const userSnap = await db.collection("users").doc(uid).get();
    const user = userSnap.data() || {};

    if (
      user.role !== "admin" &&
      getUserLinkedEntityId(user, cfg.entityType) !== session.entityId
    ) {
      throw paymentHttpsError(
          "permission-denied",
          "You are not authorized to pay for this account.",
      );
    }

    const subscriptionRef = db.collection("subscriptions")
        .doc(canonicalSubscriptionId(cfg.entityType, session.entityId));

    const subscriptionSnap = await subscriptionRef.get();

    if (!subscriptionSnap.exists) {
      throw paymentHttpsError(
          "failed-precondition",
          "No subscription plan has been assigned to this account. Please contact the administrator.",
      );
    }

    const subscription = subscriptionSnap.data() || {};

    if (
      subscription.entityType !== cfg.entityType ||
      subscription.entityId !== session.entityId
    ) {
      throw paymentHttpsError(
          "failed-precondition",
          "The subscription record does not match this account.",
      );
    }

    const allowedStatuses = [
      "pending_payment",
      "active",
      "past_due",
      "expired",
      "suspended",
    ];

    if (!allowedStatuses.includes(String(subscription.status || ""))) {
      throw paymentHttpsError(
          "failed-precondition",
          "This subscription cannot currently be paid. Please contact the administrator.",
      );
    }

    const price = await getSubscriptionPrice({
      entityType: cfg.entityType,
      pricingPlanId: subscription.pricingPlanId,
      planCode: subscription.planCode,
      billingCycle: subscription.billingCycle,
    });

    const entityName =
      entity.name ||
      entity.clinicName ||
      entity.chemistName ||
      "STAT account";

    const title =
      flow === "clinic-subscription" ?
        "Clinic Subscription" :
        flow === "lab-subscription" ?
          "Lab Subscription" :
          "Pharmacy Subscription";

    return {
      ...price,
      title,
      entityName,
      entityCode:
        entity.clinicCode ||
        entity.code ||
        entity.chemistCode ||
        "",
      description: `${entityName} subscription`,
      period:
        price.billingCycle === "monthly" ? "/ month" :
          price.billingCycle === "quarterly" ? "/ 3 months" :
            price.billingCycle === "halfYearly" ? "/ 6 months" :
              "/ year",
      currentSubscription: {
        status: subscription.status || "inactive",
        currentPeriodEnd: subscription.currentPeriodEnd || null,
        currentAmountInr:
          subscription.amountInr ??
          subscription.planAmount ??
          null,
      },
      features: Array.isArray(price.pricing.features) ?
        price.pricing.features :
        [],
    };
  }

  if (cfg.kind === "lab-order") {
    const orderId = session.referenceId;

    if (!orderId) {
      throw paymentHttpsError(
          "failed-precondition",
          "The lab order reference is missing from this payment session.",
      );
    }

    const orderSnap = await db.collection("labOrders").doc(orderId).get();

    if (!orderSnap.exists) {
      throw paymentHttpsError("not-found", "Lab order not found.");
    }

    const order = orderSnap.data() || {};

    await verifyLabOrderOwner(order, uid, session.entityId);

    const paymentStatus =
      String(order.paymentStatus || "").toLowerCase();

    const orderStatus = String(order.status || "").toLowerCase();

    if (paymentStatus === "paid") {
      throw paymentHttpsError(
          "already-exists",
          "This lab order has already been paid.",
      );
    }

    if (
      ["cancelled", "refunded"].includes(paymentStatus) ||
      ["cancelled", "refunded"].includes(orderStatus)
    ) {
      throw paymentHttpsError(
          "failed-precondition",
          "This lab order cannot be paid.",
      );
    }

    const amountInr = firstPositiveAmount(order, [
      "payableAmount",
      "amountDue",
      "grandTotal",
      "totalAmount",
      "total",
      "amountInr",
      "amount",
    ]);

    const amountPaise = amountToPaise(amountInr);
    const items = order.items || order.tests || order.testItems || [];

    return {
      amountInr: amountPaise / 100,
      amountPaise,
      title: "Lab Test Order",
      entityName: order.patientName || order.customerName || "Patient",
      entityCode: order.orderNumber || order.labOrderNumber || orderId,
      orderNumber: order.orderNumber || order.labOrderNumber || orderId,
      planName: "Lab test payment",
      period: "one-time",
      description: "Payment for lab tests",
      lineItems: Array.isArray(items) ? items : [],
      billingNote: order.labName || order.referringClinicName || "Lab order",
    };
  }

  if (cfg.kind === "advertisement") {
    const adId = session.referenceId;

    if (!adId) {
      throw paymentHttpsError(
          "failed-precondition",
          "Advertisement reference is missing from this payment session.",
      );
    }

    const adSnap = await db.collection("ads").doc(adId).get();

    if (!adSnap.exists) {
      throw paymentHttpsError(
          "not-found",
          "Advertisement campaign not found.",
      );
    }

    const ad = adSnap.data() || {};

    const userSnap = await db.collection("users").doc(uid).get();
    const user = userSnap.data() || {};

    if (
      user.role !== "admin" &&
      ad.advertiserId !== uid &&
      ad.advertiserUid !== uid &&
      ad.createdByUid !== uid &&
      session.entityId !== uid &&
      ad.advertiserId !== session.entityId
    ) {
      throw paymentHttpsError(
          "permission-denied",
          "You are not authorized to pay for this advertisement.",
      );
    }

    if (
      String(ad.planStatus || "").toLowerCase() === "active" &&
      String(ad.paymentStatus || "").toLowerCase() === "paid"
    ) {
      throw paymentHttpsError(
          "already-exists",
          "This advertisement campaign is already paid and active.",
      );
    }

    // Advertisement pricing must always come from ads/{adId}.planAmount.
    const amountPaise = amountToPaise(ad.planAmount);

    return {
      amountInr: amountPaise / 100,
      amountPaise,
      title: "STAT Advertisement",
      entityName: ad.advertiserName || "Advertiser",
      entityCode: ad.campaignCode || ad.adCode || adId,
      campaignCode: ad.campaignCode || ad.adCode || adId,
      campaignDuration:
        ad.durationLabel ||
        (ad.durationDays ? `${ad.durationDays} days` : "Campaign"),
      planName: ad.plan || "Advertisement campaign",
      period: "campaign",
      description: "STAT advertisement carousel campaign",
      billingNote:
        "Campaign activation follows verified payment and existing moderation status.",
    };
  }

  throw paymentHttpsError(
      "failed-precondition",
      "Unsupported payment flow.",
  );
}

/*
 * Create a short-lived payment session from the authenticated Flutter app.
 *
 * Subscription plan and billing cycle are read from the canonical
 * subscription document. The client cannot supply or override the price.
 */
exports.createPaymentSession = onCall(
    {region: REGION},
    async (request) => {
      if (!request.auth) {
        throw paymentHttpsError(
            "unauthenticated",
            "Sign in to start a payment.",
        );
      }

      const input = request.data || {};
      const flow = canonicalPaymentFlow(input.flow);
      const cfg = PAYMENT_FLOWS[flow];

      if (!cfg) {
        throw paymentHttpsError(
            "invalid-argument",
            "Unsupported payment flow.",
        );
      }

      const role = String(input.role || "").toLowerCase();
      const entityId = String(input.entityId || "");

      const referenceId = String(
          input.referenceId ||
          input.orderId ||
          input.campaignId ||
          input.adId ||
          "",
      );

      if (!role || !entityId) {
        throw paymentHttpsError(
            "invalid-argument",
            "role and entityId are required.",
        );
      }

      const db = admin.firestore();

      const userSnap = await db.collection("users")
          .doc(request.auth.uid)
          .get();

      if (!userSnap.exists) {
        throw paymentHttpsError(
            "permission-denied",
            "User profile not found.",
        );
      }

      const user = userSnap.data() || {};
      const isAdmin = user.role === "admin";

      if (cfg.kind === "subscription") {
        if (role !== cfg.entityType) {
          throw paymentHttpsError(
              "invalid-argument",
              "Payment flow does not match the account role.",
          );
        }

        if (
          !isAdmin &&
          getUserLinkedEntityId(user, role) !== entityId
        ) {
          throw paymentHttpsError(
              "permission-denied",
              "You are not authorized to pay for this account.",
          );
        }

        const entitySnap = await db.collection(cfg.entityCollection)
            .doc(entityId)
            .get();

        if (!entitySnap.exists) {
          throw paymentHttpsError(
              "not-found",
              "The account for this payment was not found.",
          );
        }

        if (
          flow === "lab-subscription" &&
          entitySnap.data()?.type !== "lab"
        ) {
          throw paymentHttpsError(
              "failed-precondition",
              "The selected account is not registered as a lab.",
          );
        }

        const subscriptionSnap = await db.collection("subscriptions")
            .doc(canonicalSubscriptionId(cfg.entityType, entityId))
            .get();

        if (!subscriptionSnap.exists) {
          throw paymentHttpsError(
              "failed-precondition",
              "No subscription plan has been assigned to this account. Please contact the administrator.",
          );
        }

        const subscription = subscriptionSnap.data() || {};

        if (
          subscription.entityType !== cfg.entityType ||
          subscription.entityId !== entityId
        ) {
          throw paymentHttpsError(
              "failed-precondition",
              "The subscription record does not match this account.",
          );
        }

        const allowedStatuses = [
          "pending_payment",
          "active",
          "past_due",
          "expired",
          "suspended",
        ];

        if (!allowedStatuses.includes(String(subscription.status || ""))) {
          throw paymentHttpsError(
              "failed-precondition",
              "This subscription cannot currently be paid.",
          );
        }

        // Validate the selected plan and cycle before creating the session.
        await getSubscriptionPrice({
          entityType: cfg.entityType,
          pricingPlanId: subscription.pricingPlanId,
          planCode: subscription.planCode,
          billingCycle: subscription.billingCycle,
        });
      } else if (cfg.kind === "lab-order") {
        if (role !== "patient" || !referenceId) {
          throw paymentHttpsError(
              "invalid-argument",
              "Patient role and lab order referenceId are required.",
          );
        }

        const patientSnap = await db.collection("patients")
            .doc(entityId)
            .get();

        if (!patientSnap.exists) {
          throw paymentHttpsError(
              "not-found",
              "Patient record not found.",
          );
        }

        const orderSnap = await db.collection("labOrders")
            .doc(referenceId)
            .get();

        if (!orderSnap.exists) {
          throw paymentHttpsError("not-found", "Lab order not found.");
        }

        await verifyLabOrderOwner(
            orderSnap.data() || {},
            request.auth.uid,
            entityId,
        );
      } else if (cfg.kind === "advertisement") {
        if (!referenceId) {
          throw paymentHttpsError(
              "invalid-argument",
              "Advertisement adId/referenceId is required.",
          );
        }

        const adSnap = await db.collection("ads").doc(referenceId).get();

        if (!adSnap.exists) {
          throw paymentHttpsError(
              "not-found",
              "Advertisement campaign not found.",
          );
        }

        const ad = adSnap.data() || {};

        if (
          !isAdmin &&
          ad.advertiserId !== request.auth.uid &&
          ad.advertiserUid !== request.auth.uid &&
          ad.createdByUid !== request.auth.uid &&
          ad.advertiserId !== entityId &&
          entityId !== request.auth.uid
        ) {
          throw paymentHttpsError(
              "permission-denied",
              "You are not authorized to pay for this advertisement.",
          );
        }

        amountToPaise(ad.planAmount);
      }

      const sessionId = crypto.randomBytes(32).toString("hex");

      await db.collection("paymentSessions").doc(sessionId).set({
        uid: request.auth.uid,
        role,
        entityId,
        flow,
        referenceId: referenceId || null,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
        expiresAt: admin.firestore.Timestamp.fromMillis(
            Date.now() + SESSION_TTL_MS,
        ),
        redeemed: false,
        status: "created",
      });

      return {
        success: true,
        sessionId,
        flow,
        expiresInSeconds: SESSION_TTL_MS / 1000,
      };
    },
);

/*
 * One-time payment-link redemption.
 * Returns a Firebase custom token for the payer.
 */
exports.redeemPaymentSession = onCall(
    {region: REGION},
    async (request) => {
      const sessionId = request.data?.sessionId;

      if (
        !sessionId ||
        typeof sessionId !== "string" ||
        !/^[a-f0-9]{64}$/.test(sessionId)
      ) {
        throw paymentHttpsError(
            "invalid-argument",
            "A valid payment session is required.",
        );
      }

      const db = admin.firestore();
      const sessionRef = db.collection("paymentSessions").doc(sessionId);

      let session;

      await db.runTransaction(async (tx) => {
        const snap = await tx.get(sessionRef);

        if (!snap.exists) {
          throw paymentHttpsError(
              "not-found",
              "Payment session not found.",
          );
        }

        const data = snap.data() || {};

        if (data.redeemed) {
          throw paymentHttpsError(
              "failed-precondition",
              "This payment link has already been used.",
          );
        }

        if (
          !data.expiresAt?.toMillis ||
          data.expiresAt.toMillis() < Date.now()
        ) {
          tx.update(sessionRef, {status: "expired"});

          throw paymentHttpsError(
              "deadline-exceeded",
              "This payment link has expired. Start again from STAT.",
          );
        }

        if (!PAYMENT_FLOWS[data.flow]) {
          throw paymentHttpsError(
              "failed-precondition",
              "Payment flow is not enabled.",
          );
        }

        session = data;

        tx.update(sessionRef, {
          redeemed: true,
          status: "redeemed",
          redeemedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
      });

      const customToken = await admin.auth().createCustomToken(
          session.uid,
          {role: session.role},
      );

      return {
        customToken,
        role: session.role,
        entityId: session.entityId,
        flow: session.flow,
        sessionId,
        referenceId: session.referenceId || null,
        orderId:
          session.flow === "lab-test-order" ?
            session.referenceId :
            null,
        campaignId:
          session.flow === "advertisement-carousel" ?
            session.referenceId :
            null,
      };
    },
);

/*
 * Called by pay.js after custom-token sign-in to load a trusted quote.
 */
exports.getPaymentQuote = onCall(
    {region: REGION},
    async (request) => {
      if (!request.auth) {
        throw paymentHttpsError(
            "unauthenticated",
            "Sign in to view this payment quote.",
        );
      }

      const {data: session} = await loadPaymentSession(
          request.data?.sessionId,
          request.auth.uid,
      );

      return await buildPaymentQuote(session, request.auth.uid);
    },
);

/*
 * Create Razorpay order using the amount resolved on the server.
 * Subscription plan, cycle, amount and duration are stored as a snapshot
 * so a later master price edit cannot change an already-created order.
 */
exports.createRazorpayOrder = onCall(
    {
      region: REGION,
      secrets: [RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET],
    },
    async (request) => {
      if (!request.auth) {
        throw paymentHttpsError(
            "unauthenticated",
            "Payment session authentication is required.",
        );
      }

      const {data: session} = await loadPaymentSession(
          request.data?.sessionId,
          request.auth.uid,
      );

      if (
        request.data?.flow &&
        request.data.flow !== session.flow
      ) {
        throw paymentHttpsError(
            "permission-denied",
            "Payment flow does not match the session.",
        );
      }

      if (
        request.data?.entityId &&
        request.data.entityId !== session.entityId
      ) {
        throw paymentHttpsError(
            "permission-denied",
            "Payment account does not match the session.",
        );
      }

      if (
        request.data?.entityType &&
        request.data.entityType !== session.role
      ) {
        throw paymentHttpsError(
            "permission-denied",
            "Payment role does not match the session.",
        );
      }

      const quote = await buildPaymentQuote(session, request.auth.uid);

      const db = admin.firestore();
      const paymentOrderRef = db.collection("paymentOrders").doc();

      const receipt = `STAT_${paymentOrderRef.id}`.slice(0, 40);

      let razorpayOrder;

      try {
        const response = await axios.post(
            "https://api.razorpay.com/v1/orders",
            {
              amount: quote.amountPaise,
              currency: PAYMENT_CURRENCY,
              receipt,
              notes: {
                paymentOrderId: paymentOrderRef.id,
                sessionId: request.data.sessionId,
                flow: session.flow,
                entityType: PAYMENT_FLOWS[session.flow].entityType,
                entityId: session.entityId,
                referenceId: session.referenceId || "",
              },
            },
            {
              auth: {
                username: RAZORPAY_KEY_ID.value(),
                password: RAZORPAY_KEY_SECRET.value(),
              },
              headers: {"Content-Type": "application/json"},
              timeout: 20000,
            },
        );

        razorpayOrder = response.data;
      } catch (error) {
        console.error(
            "Razorpay order creation failed:",
            error.response?.data || error.message,
        );

        throw paymentHttpsError(
            "internal",
            "Could not create the Razorpay order. Please try again.",
        );
      }

      const cfg = PAYMENT_FLOWS[session.flow];

      const orderData = {
        razorpayOrderId: razorpayOrder.id,
        sessionId: request.data.sessionId,
        uid: request.auth.uid,
        flow: session.flow,
        entityType: cfg.entityType,
        entityId: session.entityId,
        referenceId: session.referenceId || null,
        kind: cfg.kind,
        amountInr: quote.amountInr,
        amountPaise: quote.amountPaise,
        currency: PAYMENT_CURRENCY,
        planName: quote.planName || quote.title || "STAT payment",
        quoteTitle: quote.title || "STAT payment",
        status: "created",
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      };

      if (cfg.kind === "subscription") {
        orderData.pricingPlanId = quote.pricingPlanId;
        orderData.planCode = quote.planCode;
        orderData.planType = `${cfg.entityType}_subscription`;
        orderData.billingCycle = quote.billingCycle;
        orderData.billingMonths = quote.billingMonths;
        orderData.periodDays = quote.durationDays;
        orderData.entityName = quote.entityName;
      }

      await paymentOrderRef.set(orderData);

      return {
        razorpayOrderId: razorpayOrder.id,
        razorpayKeyId: RAZORPAY_KEY_ID.value(),
        amountPaise: quote.amountPaise,
        currency: PAYMENT_CURRENCY,
      };
    },
);

/*
 * Razorpay webhook.
 *
 * Only a verified Razorpay signature and captured payment can activate
 * or renew a subscription.
 *
 * Subscription records are always written to:
 * subscriptions/{entityType}__{entityId}
 */
exports.razorpayWebhook = onRequest(
    {
      region: REGION,
      invoker: "public",
      secrets: [RAZORPAY_WEBHOOK_SECRET],
    },
    async (req, res) => {
      if (req.method !== "POST") {
        res.status(405).send("Method not allowed");
        return;
      }

      const signature = req.get("X-Razorpay-Signature");

      if (!signature || !req.rawBody) {
        res.status(400).send("Missing webhook signature or body");
        return;
      }

      const expected = crypto
          .createHmac("sha256", RAZORPAY_WEBHOOK_SECRET.value())
          .update(req.rawBody)
          .digest("hex");

      let supplied;

      try {
        supplied = Buffer.from(signature, "hex");
      } catch (error) {
        res.status(401).send("Invalid webhook signature");
        return;
      }

      const expectedBuffer = Buffer.from(expected, "hex");

      if (
        supplied.length !== expectedBuffer.length ||
        !crypto.timingSafeEqual(supplied, expectedBuffer)
      ) {
        res.status(401).send("Invalid webhook signature");
        return;
      }

      try {
        const eventName = req.body?.event;

        if (
          eventName !== "payment.captured" &&
          eventName !== "order.paid"
        ) {
          res.status(200).json({received: true, ignored: true});
          return;
        }

        const payment = req.body?.payload?.payment?.entity;

        if (
          !payment?.id ||
          !payment?.order_id ||
          payment.status !== "captured"
        ) {
          res.status(200).json({
            received: true,
            ignored: true,
            reason: "payment_not_captured",
          });
          return;
        }

        const db = admin.firestore();

        const orderQuery = await db.collection("paymentOrders")
            .where("razorpayOrderId", "==", payment.order_id)
            .limit(1)
            .get();

        if (orderQuery.empty) {
          console.error(
              "Razorpay webhook order not found:",
              payment.order_id,
          );

          res.status(404).send("Payment order not found");
          return;
        }

        const orderDoc = orderQuery.docs[0];
        const initialOrder = orderDoc.data() || {};

        if (
          Number(payment.amount) !== Number(initialOrder.amountPaise) ||
          payment.currency !== initialOrder.currency
        ) {
          console.error(
              "Razorpay payment amount/currency mismatch",
              payment.id,
          );

          res.status(400).send("Payment amount or currency mismatch");
          return;
        }

        const paymentRef = db.collection("paymentTransactions")
            .doc(payment.id);

        await db.runTransaction(async (tx) => {
          const [freshOrderSnap, paymentSnap] = await Promise.all([
            tx.get(orderDoc.ref),
            tx.get(paymentRef),
          ]);

          const freshOrder = freshOrderSnap.data() || {};

          // Idempotency: Razorpay can send the same event more than once.
          if (paymentSnap.exists || freshOrder.status === "paid") {
            return;
          }

          if (freshOrder.status !== "created") {
            throw new Error(
                `Unexpected payment order status: ${freshOrder.status}`,
            );
          }

          const cfg = PAYMENT_FLOWS[freshOrder.flow];

          if (!cfg) {
            throw new Error(
                `Unsupported flow on payment order ${orderDoc.id}`,
            );
          }

          let subscriptionRef = null;
          let subscriptionSnap = null;
          let referenceSnap = null;

          if (cfg.kind === "subscription") {
            subscriptionRef = db.collection("subscriptions")
                .doc(canonicalSubscriptionId(
                    cfg.entityType,
                    freshOrder.entityId,
                ));

            subscriptionSnap = await tx.get(subscriptionRef);

            if (!subscriptionSnap.exists) {
              throw new Error(
                  `Canonical subscription not found: ${subscriptionRef.id}`,
              );
            }

            const currentSub = subscriptionSnap.data() || {};

            if (
              currentSub.entityType !== cfg.entityType ||
              currentSub.entityId !== freshOrder.entityId
            ) {
              throw new Error(
                  `Canonical subscription does not match payment order: ${subscriptionRef.id}`,
              );
            }
          } else if (
            cfg.kind === "lab-order" ||
            cfg.kind === "advertisement"
          ) {
            referenceSnap = await tx.get(
                db.collection(cfg.referenceCollection)
                    .doc(freshOrder.referenceId),
            );

            if (!referenceSnap.exists) {
              throw new Error(
                  `Referenced ${cfg.referenceCollection} document no longer exists.`,
              );
            }
          }

          // All transaction reads are complete. Writes begin here.

          tx.set(paymentRef, {
            paymentId: payment.id,
            razorpayOrderId: payment.order_id,
            paymentOrderId: orderDoc.id,
            uid: freshOrder.uid,
            entityType: freshOrder.entityType,
            entityId: freshOrder.entityId,
            referenceId: freshOrder.referenceId || null,
            flow: freshOrder.flow,
            amountPaise: payment.amount,
            amountInr: payment.amount / 100,
            currency: payment.currency,
            status: "captured",
            method: payment.method || null,
            email: payment.email || null,
            contact: payment.contact || null,
            capturedAt: payment.created_at ?
              admin.firestore.Timestamp.fromMillis(
                  payment.created_at * 1000,
              ) :
              admin.firestore.FieldValue.serverTimestamp(),
            createdAt: admin.firestore.FieldValue.serverTimestamp(),
          });

          tx.update(orderDoc.ref, {
            status: "paid",
            paymentId: payment.id,
            paidAt: admin.firestore.FieldValue.serverTimestamp(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          });

          if (cfg.kind === "subscription") {
            const now = new Date();
            const oldSub = subscriptionSnap.data() || {};

            const oldEnd = readTimestampDate(
                oldSub.currentPeriodEnd,
            );

            // If the customer still has paid time remaining, renewal
            // starts from the existing expiry date. Otherwise it starts now.
            const periodStart =
              oldEnd && oldEnd > now ? oldEnd : now;

            const durationDays = Number(freshOrder.periodDays || 30);

            if (
              !Number.isFinite(durationDays) ||
              durationDays <= 0
            ) {
              throw new Error(
                  `Invalid subscription duration on payment order ${orderDoc.id}`,
              );
            }

            const periodEnd = addDays(periodStart, durationDays);

            const subscriptionData = {
              entityType: cfg.entityType,
              entityId: freshOrder.entityId,

              pricingPlanId: freshOrder.pricingPlanId || null,
              planCode: freshOrder.planCode || null,
              planType: freshOrder.planType || `${cfg.entityType}_subscription`,
              planName: freshOrder.planName || "Subscription",

              billingCycle: freshOrder.billingCycle || "monthly",
              billingMonths: Number(freshOrder.billingMonths || 1),
              durationDays,

              // The amount stored here is the amount actually paid.
              // A future master price change will not rewrite this record.
              amountInr: Number(freshOrder.amountInr),
              planAmount: Number(freshOrder.amountInr),
              currency: freshOrder.currency || PAYMENT_CURRENCY,

              status: "active",
              currentPeriodStart:
                admin.firestore.Timestamp.fromDate(periodStart),
              currentPeriodEnd:
                admin.firestore.Timestamp.fromDate(periodEnd),

              autoRenew: oldSub.autoRenew === true,
              cancelAtPeriodEnd: false,
              gracePeriodDays: Number(oldSub.gracePeriodDays || 7),

              lastPaymentId: payment.id,
              lastPaymentOrderId: orderDoc.id,
              lastPaymentAt:
                admin.firestore.FieldValue.serverTimestamp(),

              updatedAt:
                admin.firestore.FieldValue.serverTimestamp(),
            };

            if (!subscriptionSnap.exists) {
              tx.set(subscriptionRef, {
                ...subscriptionData,
                createdAt:
                  admin.firestore.FieldValue.serverTimestamp(),
              });
            } else {
              tx.update(subscriptionRef, subscriptionData);
            }
          } else if (cfg.kind === "lab-order") {
            tx.update(referenceSnap.ref, {
              paymentStatus: "paid",
              paymentProvider: "razorpay",
              paymentId: payment.id,
              paymentOrderId: orderDoc.id,
              paidAmountInr: freshOrder.amountInr,
              paidAt: admin.firestore.FieldValue.serverTimestamp(),
              updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            });
          } else if (cfg.kind === "advertisement") {
            const ad = referenceSnap.data() || {};
            const nowTs = admin.firestore.Timestamp.now();

            const adUpdate = {
              planStatus: "active",
              paymentStatus: "paid",
              paymentProvider: "razorpay",
              paymentId: payment.id,
              paymentOrderId: orderDoc.id,
              paidAmount: freshOrder.amountInr,
              paidAt: admin.firestore.FieldValue.serverTimestamp(),
              planActivatedAt:
                admin.firestore.FieldValue.serverTimestamp(),
              updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            };

            if (!ad.startAt) {
              adUpdate.startAt = nowTs;
            }

            if (!ad.planExpiresAt && ad.endAt) {
              adUpdate.planExpiresAt = ad.endAt;
            }

            const days = Number(
                ad.planDurationDays || ad.durationDays || 0,
            );

            if (
              !ad.endAt &&
              Number.isFinite(days) &&
              days > 0
            ) {
              const end = addDays(new Date(), days);

              adUpdate.endAt =
                admin.firestore.Timestamp.fromDate(end);

              adUpdate.planExpiresAt =
                admin.firestore.Timestamp.fromDate(end);
            }

            // Deliberately do not overwrite `status`.
            // It may represent moderation approval.
            tx.update(referenceSnap.ref, adUpdate);
          }
        });

        res.status(200).json({received: true});
      } catch (error) {
        console.error(
            "Razorpay webhook processing failed:",
            error,
        );

        res.status(500).send("Webhook processing failed");
      }
    },
);
