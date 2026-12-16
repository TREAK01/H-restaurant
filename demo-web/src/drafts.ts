// Private to this browser. Demo scenarios must never write to real drafts.
export interface Draft {
  dishes: string[];
  quantities: Record<string, string>;
  note: string;
}
const preview = new Map<string, Draft>();
const prefix = "hejiali.order.v1/";
export function draftKey(who: string, key: string) {
  return prefix + who + "/" + key;
}
export function readDraft(id: string, scenario: string): Draft | undefined {
  if (scenario) return preview.get(id);
  try {
    return JSON.parse(localStorage.getItem(id) ?? "null") ?? undefined;
  } catch {
    return undefined;
  }
}
export function clearDraft(id: string, scenario: string) {
  if (scenario) preview.delete(id);
  else localStorage.removeItem(id);
}
export function resetDrafts(previewOnly = false) {
  preview.clear();
  if (!previewOnly)
    for (const k of Object.keys(localStorage)) if (k.startsWith(prefix)) localStorage.removeItem(k);
}
export function captureDraft(form: HTMLFormElement, scenario: string) {
  const dishes = Array.from(
    form.querySelectorAll<HTMLInputElement>("[name=dish]:checked:enabled"),
    (x) => x.value,
  );
  const quantities: Record<string, string> = {};
  for (const field of form.querySelectorAll<HTMLInputElement>("[name^=qty-]"))
    if (field.value !== field.dataset.initial) quantities[field.name] = field.value;
  const note = form.querySelector<HTMLInputElement>("[name=note]")!.value;
  const id = form.dataset.draft!;
  if (!dishes.length && !note && !Object.keys(quantities).length) return clearDraft(id, scenario);
  const data = { dishes, quantities, note };
  if (scenario) preview.set(id, data);
  else localStorage.setItem(id, JSON.stringify(data));
}
export function restoreDraft(form: HTMLFormElement, id: string, scenario: string) {
  form.dataset.draft = id;
  const data = readDraft(id, scenario);
  if (!data) return;
  for (const field of form.querySelectorAll("input")) {
    if (field.name === "dish" && !field.disabled) field.checked = data.dishes.includes(field.value);
    if (field.name === "note") field.value = data.note;
    if (field.name.startsWith("qty-") && field.name in data.quantities)
      field.value = data.quantities[field.name];
  }
}
