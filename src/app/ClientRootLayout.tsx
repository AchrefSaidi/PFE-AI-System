"use client";

import { useState } from "react";
import Aurora from "./Aurora";
import Sidebar from "@/components/Sidebar";
import { Menu, ChevronLeft } from "lucide-react";

export default function ClientRootLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  const [sidebarOpen, setSidebarOpen] = useState(true);

  return (
    <div className="flex min-h-screen relative overflow-hidden">
      <div className="fixed inset-0 -z-10">
        <Aurora
          colorStops={["#1edf5e", "#B19EEF", "#5227FF"]}
          blend={0.5}
          amplitude={1.0}
          speed={0.9}
        />
      </div>

      {sidebarOpen && <Sidebar />}

      <div className="flex-1 relative">
        <div className="sticky top-0 z-20 p-4 flex items-center bg-white/10 backdrop-blur-md border-b border-white/10">
          <button
            onClick={() => setSidebarOpen(!sidebarOpen)}
            aria-label={sidebarOpen ? "Hide sidebar" : "Show sidebar"}
            className="p-2 rounded hover:bg-white/20 transition"
          >
            {sidebarOpen ? (
              <ChevronLeft size={24} color="white" />
            ) : (
              <Menu size={24} color="white" />
            )}
          </button>
        </div>

        <main className="p-6">{children}</main>
      </div>
    </div>
  );
}
