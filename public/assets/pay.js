// public/assets/pay.js
// Shared STAT / DoctoGP payment page client.
// Amounts and order details are always obtained from trusted Cloud Functions;
// this file never calculates a payable amount from browser-supplied data.

import { initializeApp } from "https://www.gstatic.com/firebasejs/10.12.2/firebase-app.js";
import {
  getAuth,
  signInWithCustomToken,
} from "https://www.gstatic.com/firebasejs/10.12.2/firebase-auth.js";
import {
  getFunctions,
  httpsCallable,
} from "https://www.gstatic.com/firebasejs/10.12.2/firebase-functions.js";

// ─── FIREBASE CONFIG ─────────────────────────────────────────
const firebaseConfig = {
  apiKey: "AIzaSyDBvdyvkc1uz6430e1n7Zv1scCiq-8KXdM",
  authDomain: "doctogp-40a97.firebaseapp.com",
  projectId: "doctogp-40a97",
  storageBucket: "doctogp-40a97.firebasestorage.app",
  messagingSenderId: "205040481875",
  appId: "1:205040481875:web:b23f43d0a043ca3582f8a6",
  measurementId: "G-7WCMCVJP8N",
};
const REGION = "asia-south1";

// Flow names are authoritative values stored in paymentSessions by the
// Flutter app / createPaymentSession Cloud Function.
const FLOW_CONFIG = {
  "clinic-subscription": {
    title: "Clinic Subscription",
    icon: "🏥",
    period: "/ month",
    type: "subscription",
    features: [
      "Patient records and appointments",
      "Live queue and team management",
      "Lab and pharmacy integration",
      "Subscription support",
    ],
  },
  "lab-subscription": {
    title: "Lab Subscription",
    icon: "🧪",
    period: "/ month",
    type: "subscription",
    features: [
      "Lab order management",
      "Sample tracking and reports",
      "Clinic integration",
      "Report delivery support",
    ],
  },
  "chemist-subscription": {
    title: "Pharmacy Subscription",
    icon: "💊",
    period: "/ month",
    type: "subscription",
    features: [
      "Prescription order management",
      "Medicine billing and fulfilment",
      "Delivery tracking",
      "Pharmacy support",
    ],
  },
  "lab-test-order": {
    title: "Lab Test Order",
    icon: "🧪",
    period: "one-time",
    type: "order",
    features: [
      "Tests and charges confirmed by the selected lab",
      "Secure payment through Razorpay",
      "Reports available through STAT",
    ],
  },
  // Backward-compatible alias. New app builds should use lab-test-order.
  "lab-order": {
    title: "Lab Test Order",
    icon: "🧪",
    period: "one-time",
    type: "order",
    features: [
      "Tests and charges confirmed by the selected lab",
      "Secure payment through Razorpay",
      "Reports available through STAT",
    ],
  },
  "advertisement-carousel": {
    title: "STAT Advertisement Campaign",
    icon: "📣",
    period: "campaign",
    type: "advertisement",
    features: [
      "Carousel placement in the STAT app",
      "Campaign duration and placement as selected",
      "Payment recorded after Razorpay verification",
      "Ad moderation status remains subject to approval",
    ],
  },
  // Backward-compatible alias. New app builds should use advertisement-carousel.
  "ad-carousel": {
    title: "STAT Advertisement Campaign",
    icon: "📣",
    period: "campaign",
    type: "advertisement",
    features: [
      "Carousel placement in the STAT app",
      "Campaign duration and placement as selected",
      "Payment recorded after Razorpay verification",
      "Ad moderation status remains subject to approval",
    ],
  },
};

const app = initializeApp(firebaseConfig);
const auth = getAuth(app);
const functions = getFunctions(app, REGION);
const call = (name) => httpsCallable(functions, name);

let activeSession = null;
let activeQuote = null;
let activeConfig = null;

main().catch((error) => {
  console.error("Payment page boot error:", error);
  showError("Could not start payment.", friendlyError(error));
});

async function main() {
  const sessionId = new URLSearchParams(window.location.search).get("session");
  if (!sessionId) {
    showError(
      "Invalid payment link.",
      "Open the payment link from the STAT app. If it has expired, return to the app and start payment again.",
    );
    return;
  }

  // 1. Redeem the one-time session. Server returns the flow and the exact
  // order/campaign references attached to the session; never accept those
  // references from query-string parameters.
  let session;
  try {
    const result = await call("redeemPaymentSession")({ sessionId });
    session = result.data;
  } catch (error) {
    console.error("Payment session redemption failed:", error);
    showError(
      "This payment link is invalid or expired.",
      "Payment links can only be used once and are valid for a limited time. Please reopen the STAT app and try again.",
    );
    return;
  }

  if (!session?.customToken || !session?.flow || !(session?.sessionId || sessionId)) {
    showError("Invalid payment session.", "Please return to STAT and start payment again.");
    return;
  }

  // 2. Authenticate the payment browser as the original signed-in user.
  try {
    await signInWithCustomToken(auth, session.customToken);
  } catch (error) {
    console.error("Payment auth failed:", error);
    showError("Could not verify your account.", "Please reopen the payment link from STAT.");
    return;
  }

  const config = FLOW_CONFIG[session.flow];
  if (!config) {
    showError(
      "Unsupported payment type.",
      `The payment flow “${session.flow}” is not enabled on this payment page. Update the STAT app and try again.`,
    );
    return;
  }

  activeSession = session;
  activeConfig = config;

  // 3. The server loads the correct Firestore document(s), verifies ownership
  // and status, and returns the payable quote. This is required for variable
  // bills (chemist orders, lab orders) and campaign-specific ad pricing.
  // It centralises subscription pricing, the lab order billableAmount,
  // and the ad campaign planAmount. Medicine orders and Pill Guard are
  // deliberately not Razorpay flows in this implementation.
  try {
    const result = await call("getPaymentQuote")({ sessionId });
    activeQuote = result.data;
  } catch (error) {
    console.error("Payment quote could not be loaded:", error);
    showError(
      "Unable to prepare your payment.",
      friendlyError(error) || "The bill, campaign or pricing could not be verified. Please return to STAT.",
    );
    return;
  }

  if (!activeQuote || !Number.isFinite(Number(activeQuote.amountInr)) || Number(activeQuote.amountInr) <= 0) {
    showError("Invalid payment amount.", "The server did not return a valid payable amount. Please contact support.");
    return;
  }

  renderPage({ session, config, quote: activeQuote });
}

function renderPage({ session, config, quote }) {
  hide("loading");
  show("content");

  setText("flowIcon", quote.icon || config.icon);
  setText("flowTitle", quote.title || config.title);
  setText("entityName", quote.entityName || quote.customerName || "STAT customer");

  const code = quote.entityCode || quote.orderNumber || quote.campaignCode || "";
  if (code) {
    setText("entityCode", code);
    show("entityCode");
  } else {
    hide("entityCode");
  }

  const amount = Number(quote.amountInr);
  const formattedAmount = formatInr(amount);
  setText("amount", `₹${formattedAmount}`);
  setText("period", quote.period || config.period);
  setText("planName", quote.planName || quote.summary || config.title);

  const features = Array.isArray(quote.features) && quote.features.length
    ? quote.features
    : config.features;
  const featureList = byId("features");
  if (featureList) {
    featureList.replaceChildren();
    for (const feature of features) {
      const item = document.createElement("li");
      item.textContent = String(feature);
      featureList.appendChild(item);
    }
  }

  // Optional order/campaign detail area. Existing pay.html remains compatible;
  // if these elements are added later, the page will populate them safely.
  renderOptionalLineItems(quote.lineItems || quote.items || []);
  renderOptionalText("paymentDescription", quote.description || quote.billingNote || "");
  renderOptionalText("campaignDuration", quote.campaignDuration || quote.durationLabel || "");

  if (config.type === "subscription" && quote.currentSubscription) {
    renderCurrentSubscription(quote.currentSubscription);
  }

  if (config.type === "product") {
    renderDeliveryAddress(quote.deliveryAddress || quote.customerAddress || null);
  }

  const payButton = byId("payBtn");
  const payLabel = byId("payBtnLabel");
  if (!payButton || !payLabel) {
    throw new Error("Payment page is missing the payBtn or payBtnLabel element.");
  }

  const label = `Pay ${formattedAmount} with Razorpay`;
  payLabel.textContent = label;
  payButton.disabled = false;
  payButton.addEventListener("click", async () => {
    payButton.disabled = true;
    payLabel.textContent = "Preparing secure payment…";
    try {
      await startRazorpayCheckout();
    } catch (error) {
      console.error("Razorpay checkout error:", error);
      payButton.disabled = false;
      payLabel.textContent = label;
      alert(friendlyError(error) || "Could not start payment. Please try again.");
    }
  }, { once: false });
}

function renderCurrentSubscription(subscription) {
  show("currentSubBlock");
  const status = String(subscription.status || "").toLowerCase();
  const endDate = toDate(subscription.currentPeriodEnd);
  const isActive = status === "active" && endDate && endDate > new Date();

  setText("currentSubIcon", isActive ? "🟢" : "🟡");
  setText("currentSubTitle", isActive
    ? "Subscription active"
    : status === "cancelled" ? "Subscription cancelled" : "Subscription expired");

  if (endDate) {
    const date = endDate.toLocaleDateString("en-IN", {
      day: "numeric", month: "short", year: "numeric",
    });
    setText("currentSubDetail", isActive
      ? `Currently active until ${date}. Renewing extends from this date.`
      : `Previous period ended on ${date}. Renewing starts a new period from today.`);
  } else {
    setText("currentSubDetail", "Renewing will activate your subscription.");
  }

  if (isActive) {
    show("renewalNote");
    setText("renewalText", "Your new billing period will be added to the end of your current one — you won't lose any paid days.");
  }
}

function renderDeliveryAddress(address) {
  show("deliveryBlock");
  let formatted = "";
  if (typeof address === "string") {
    formatted = address;
  } else if (address && typeof address === "object") {
    formatted = [
      address.line1, address.line2, address.area, address.city,
      address.state, address.pincode, address.postalCode,
    ].filter(Boolean).join(", ");
  }
  setText("deliveryAddress", formatted || "Our team will contact you to confirm the delivery address.");
}

function renderOptionalLineItems(items) {
  const container = byId("paymentLineItems");
  if (!container) return;
  container.replaceChildren();
  if (!Array.isArray(items) || !items.length) {
    hideElement(container);
    return;
  }
  showElement(container);
  for (const entry of items) {
    const row = document.createElement("div");
    row.className = "payment-line-item";
    const name = document.createElement("span");
    name.textContent = String(entry.name || entry.label || entry.testName || entry.medicineName || "Item");
    const price = document.createElement("span");
    const lineAmount = Number(entry.lineTotal ?? entry.amount ?? entry.total ?? 0);
    price.textContent = Number.isFinite(lineAmount) ? `₹${formatInr(lineAmount)}` : "";
    row.append(name, price);
    container.appendChild(row);
  }
}

function renderOptionalText(id, value) {
  if (!value) return;
  setText(id, value);
  show(id);
}

// ─── RAZORPAY ────────────────────────────────────────────────
async function startRazorpayCheckout() {
  if (!activeSession || !activeQuote || !activeConfig) {
    throw new Error("Payment session is not ready. Refresh and try again.");
  }

  // Server revalidates the session, entity/order/campaign state and price.
  // The client does not send an amount or editable item list.
  const sessionId =
    activeSession.sessionId || new URLSearchParams(window.location.search).get("session");
  const { data: order } = await call("createRazorpayOrder")({ sessionId });

  if (!order?.razorpayOrderId || !order?.razorpayKeyId || !order?.amountPaise) {
    throw new Error("The payment server did not return a valid Razorpay order.");
  }

  if (typeof window.Razorpay !== "function") {
    throw new Error("Razorpay Checkout did not load. Please refresh the page.");
  }

  const quote = activeQuote;
  const options = {
    key: order.razorpayKeyId,
    order_id: order.razorpayOrderId,
    amount: order.amountPaise,
    currency: order.currency || "INR",
    name: "STAT",
    description: quote.description || quote.title || activeConfig.title,
    prefill: {
      name: quote.customerName || "",
      email: quote.customerEmail || "",
      contact: quote.customerPhone || "",
    },
    notes: {
      flow: activeSession.flow,
      entityId: activeSession.entityId,
      paymentSessionId:
        activeSession.sessionId || new URLSearchParams(window.location.search).get("session") || "",
      referenceId:
        activeSession.referenceId || activeSession.orderId || activeSession.adId || activeSession.campaignId || "",
    },
    theme: { color: "#00BFA6" },
    handler: (response) => {
      // Payment entitlement/order activation is webhook-only. The browser
      // callback is used only for navigation and is not treated as proof.
      const params = new URLSearchParams({
        payment: response.razorpay_payment_id || "",
        flow: activeSession.flow,
        status: "processing",
      });
      window.location.href = `/success.html?${params.toString()}`;
    },
    modal: {
      ondismiss: () => resetPayButton(),
    },
  };

  const checkout = new window.Razorpay(options);
  checkout.on("payment.failed", (response) => {
    console.error("Razorpay payment failed:", response?.error);
    alert(response?.error?.description || "Payment failed. Please try again.");
    resetPayButton();
  });
  checkout.open();
}

function resetPayButton() {
  const button = byId("payBtn");
  const label = byId("payBtnLabel");
  if (button) button.disabled = false;
  if (label && activeQuote) {
    label.textContent = `Pay ${formatInr(Number(activeQuote.amountInr))} with Razorpay`;
  }
}

// ─── DOM / FORMATTING HELPERS ─────────────────────────────────
function byId(id) {
  return document.getElementById(id);
}
function setText(id, value) {
  const element = byId(id);
  if (element) element.textContent = value == null ? "" : String(value);
}
function show(id) {
  const element = byId(id);
  if (element) element.classList.remove("hidden");
}
function hide(id) {
  const element = byId(id);
  if (element) element.classList.add("hidden");
}
function showElement(element) {
  element.classList.remove("hidden");
}
function hideElement(element) {
  element.classList.add("hidden");
}
function formatInr(value) {
  return Number(value).toLocaleString("en-IN", {
    minimumFractionDigits: Number.isInteger(Number(value)) ? 0 : 2,
    maximumFractionDigits: 2,
  });
}
function toDate(value) {
  if (!value) return null;
  if (typeof value.toDate === "function") return value.toDate();
  if (value instanceof Date) return value;
  const date = new Date(value);
  return Number.isNaN(date.getTime()) ? null : date;
}
function friendlyError(error) {
  const message = error?.message || error?.details || "";
  return String(message).replace(/^FirebaseError:\s*/i, "");
}
function showError(title, text) {
  hide("loading");
  hide("content");
  show("error");
  setText("errorTitle", title || "Something went wrong");
  setText("errorText", text || "");
}
