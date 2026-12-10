import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import "@fontsource/manrope/600.css";
import "@fontsource/manrope/700.css";
import "@fontsource/source-sans-3/400.css";
import "@fontsource/source-sans-3/600.css";
import { App } from "./App";
import "./styles.css";

const root = document.getElementById("root");
if (!root) {
  throw new Error("Не найден корень окна.");
}

createRoot(root).render(
  <StrictMode>
    <App />
  </StrictMode>,
);
