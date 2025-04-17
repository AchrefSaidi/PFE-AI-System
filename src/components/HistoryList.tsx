"use client";

import React, { useEffect, useState } from "react";
import ActiveLink from "./ActiveLink";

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
    <div>
      {loading ? (
        <p>Loading...</p>
      ) : error ? (
        <p>{error}</p>
      ) : requests.length === 0 ? (
        <p>No requests found. Please submit a request.</p>
      ) : (
        <ul>
          {requests.map((request) => (
            <li
              key={request.id}
              className="flex justify-between items-center border-b py-2"
            >
              <ActiveLink
                href={`/requests/${request.id}`}
                activeClassName="active"
              >
                {request.input}
              </ActiveLink>
              <button
                onClick={() => handleDelete(request.id)}
                className="bg-red-600 text-white px-2 py-1 rounded hover:bg-red-700 transition"
              >
                Delete
              </button>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
};

export default HistoryList;
