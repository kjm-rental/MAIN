import { renderToStaticMarkup } from "react-dom/server";
import { createElement } from "react";
import { expect, it, vi } from "vitest";
import type { MotorcycleModel } from "@/types/motorcycle";
vi.mock("@/components/website/motorcycle-visual", () => ({
  MotorcycleVisual: () => createElement("div", null, "Motorcycle image"),
}));
import { MotorcycleCard } from "./motorcycle-card";
it("shows model colors as information rather than selectable options", () => {
  const motorcycle: MotorcycleModel = {
    slug: "test-ride",
    model: "Test ride",
    dailyRatePhp: 499,
    description: "Test model",
    specifications: {
      manufacturer: "Test",
      exactModelName: null,
      modelYear: null,
      engineDisplacementCc: null,
      transmission: null,
      fuelTankCapacityLiters: null,
      coolingSystem: null,
      startingSystem: null,
      brakingSystem: null,
      category: null,
      notableFeatures: [],
      verificationStatus: "pending",
      verificationNote: "",
      sourceUrl: null,
    },
    colors: ["Black", "White"],
  };
  const html = renderToStaticMarkup(
    createElement(MotorcycleCard, { motorcycle }),
  );
  expect(html).toContain("Colors:");
  expect(html).toContain("Black · White");
  expect(html).not.toContain('type="radio"');
  expect(html).toContain("Book your ride");
});
