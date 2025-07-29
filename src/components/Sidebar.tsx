import React from "react";
import HistoryList from "./HistoryList";

const Sidebar = () => {
  return (
    <aside
      className="w-64 p-6 h-screen sticky top-0 z-10 
      bg-white/5 backdrop-blur-md 
      border-r border-white/10 
      text-white shadow-inner shadow-white/5"
    >
      <h2 className="text-2xl font-semibold mb-6">Request History</h2>
      <HistoryList />
    </aside>
  );
};

export default Sidebar;
