import { greeting } from "./greeting";

const app = document.querySelector("#app");
if (app) app.textContent = greeting();
