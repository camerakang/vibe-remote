import React from "react";
import ReactDOM from "react-dom/client";
import "@/styles/globals.css";
import { OverlayApp } from "./OverlayApp";

ReactDOM.createRoot(document.getElementById("overlay-root")!).render(
  <React.StrictMode>
    <OverlayApp />
  </React.StrictMode>,
);
