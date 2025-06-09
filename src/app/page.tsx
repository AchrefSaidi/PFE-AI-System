"use client";

import { useState } from "react";
import Image from "next/image";
import Link from "next/link";

export default function Home() {
  const [input, setInput] = useState("");
  const [loading, setLoading] = useState(false);
  const [message, setMessage] = useState("");

  const handleSubmit = async () => {
    if (!input.trim()) return;

    setLoading(true);
    setMessage("");

    try {
      const res = await fetch("/api/requests", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ input }),
      });

      if (res.ok) {
        setMessage("✅ Request submitted successfully!");
        setInput("");
        window.dispatchEvent(new Event("requestAdded"));
      } else {
        setMessage("❌ Error submitting request.");
      }
    } catch (error) {
      console.error("Request error:", error);
      setMessage("❌ Network error. Try again.");
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="min-h-screen flex flex-col items-center justify-center bg-gray-100 p-6">
      <main className="text-center space-y-6 max-w-2xl w-full">
        <Image
          src="/root-capital.png"
          alt="Root Capital Logo"
          width={180}
          height={38}
          className="mx-auto"
        />
        <h1 className="text-4xl font-bold text-gray-900">
          Welcome to Root Capital!
        </h1>
        <p className="text-lg text-gray-700">
          Unleashing AI-powered wisdom to amplify global humanitarian impact.
        </p>

        <textarea
          placeholder="Type your question here..."
          value={input}
          onChange={(e) => setInput(e.target.value)}
          onKeyDown={(e) => e.key === "Enter" && !e.shiftKey && handleSubmit()}
          className="w-full h-24 p-4 border border-gray-300 rounded-lg shadow-md focus:ring-2 focus:ring-blue-600 resize-none text-gray-800"
          disabled={loading}
        />

        <div className="flex flex-col sm:flex-row sm:items-center sm:justify-center gap-4">
          <button
            onClick={handleSubmit}
            disabled={loading || !input.trim()}
            className={`inline-flex items-center justify-center rounded-lg px-6 py-3 text-lg font-semibold shadow-md transition-all ${
              loading || !input.trim()
                ? "bg-gray-400 cursor-not-allowed"
                : "bg-blue-600 hover:bg-blue-700 text-white"
            }`}
          >
            {loading ? "Loading..." : "Submit"}
          </button>

          <Link href="/acra-chat">
            <button className="px-6 py-3 rounded-lg bg-gray-800 text-white font-semibold hover:bg-gray-900 transition">
              Acra chat
            </button>
          </Link>
        </div>

        {message && (
          <p
            className={`mt-4 text-lg font-medium ${
              message.startsWith("✅") ? "text-green-600" : "text-red-600"
            }`}
          >
            {message}
          </p>
        )}
        <a
          href="https://www.notion.so/think-it/One-pager-14d1dc6e8f4380ba8ec5e38b85970939?pvs=4"
          className="inline-flex items-center justify-center rounded-lg bg-gradient-to-r from-rose-600 to-red-500 py-3 px-6 text-lg font-semibold shadow-md transition-all hover:from-red-600 hover:to-rose-500 hover:scale-105"
          style={{ color: "white" }}
          target="_blank"
          rel="noopener noreferrer"
        >
          Explore Root Capital
        </a>
      </main>
    </div>
  );
}
