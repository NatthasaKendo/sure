import { Controller } from "@hotwired/stimulus";

// Connects to data-controller="house-plan-item-form"
// A lump sum lands in a single month, so the end month and the linked
// categories only apply to recurring income and expense items.
export default class extends Controller {
  static targets = ["kind", "recurringOnly"];

  connect() {
    this.refresh();
  }

  refresh() {
    const lumpSum = this.kindTarget.value === "lump_sum";

    this.recurringOnlyTargets.forEach((element) => {
      element.hidden = lumpSum;
    });
  }
}
