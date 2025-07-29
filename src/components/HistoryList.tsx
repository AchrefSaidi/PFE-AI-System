"use client";

import React, { useEffect, useState } from "react";
import ActiveLink from "./ActiveLink";
import { Trash2 } from "lucide-react";

interface Request {
  id: string;
  input: string;
  created_at: string;
}

const HistoryList = () => {
  const [requests, setRequests] = useState<Request[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    const fetchRequests = async () => {
      try {
        const res = await fetch("/api/requests");
        const data = await res.json();
        setRequests(data);
      } catch (error) {
        console.error("Failed to load requests", error);
        setError("Error fetching requests.");
      } finally {
        setLoading(false);
      }
    };
    fetchRequests();

    const handleRequestAdded = () => fetchRequests();
    window.addEventListener("requestAdded", handleRequestAdded);

    const handleRequestDeleted = (event: Event) => {
      const deletedId = (event as CustomEvent<string>).detail;
      setRequests((prev) => prev.filter((req) => req.id !== deletedId));
    };

    window.addEventListener("requestDeleted", handleRequestDeleted);

    return () => {
      window.removeEventListener("requestAdded", handleRequestAdded);
      window.removeEventListener("requestDeleted", handleRequestDeleted);
    };
  }, []);

  const handleDelete = async (id: string) => {
    const confirmDelete = window.confirm(
      "Are you sure you want to delete this request?"
    );
    if (!confirmDelete) return;

    try {
      const res = await fetch(`/api/requests/${id}`, { method: "DELETE" });
      if (res.ok) {
        setRequests((prev) => prev.filter((req) => req.id !== id));
      } else {
        alert("❌ Failed to delete request.");
      }
    } catch (error) {
      console.error("Error deleting request:", error);
      alert("❌ Network error. Try again.");
    }
  };

  return (
    <div className="space-y-2">
      {loading ? (
        <p className="text-sm text-gray-300">Loading...</p>
      ) : error ? (
        <p className="text-sm text-red-400">{error}</p>
      ) : requests.length === 0 ? (
        <p className="text-sm text-gray-400">
          No requests found. Please submit a request.
        </p>
      ) : (
        <ul className="space-y-1">
          {requests.map((request) => (
            <li
              key={request.id}
              className="group flex items-center justify-between p-2 rounded-lg hover:bg-white/10 transition"
            >
              <ActiveLink
                href={`/requests/${request.id}`}
                activeClassName="font-semibold text-white"
              >
                <span className="truncate max-w-[180px] block text-sm">
                  {request.input}
                </span>
              </ActiveLink>
              <button
                onClick={() => handleDelete(request.id)}
                className="opacity-0 group-hover:opacity-100 text-red-400 hover:text-red-500 transition"
                aria-label="Delete"
              >
                <Trash2 size={16} />
              </button>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
};

export default HistoryList;
