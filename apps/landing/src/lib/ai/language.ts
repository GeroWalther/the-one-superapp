/**
 * Everything James says is read aloud, and shortened German such as
 * "Wie geht's dir" is easily heard as the wrong "Wie geht dir". German
 * therefore always uses the complete forms: "geht es", "gibt es".
 * Only German words are touched, so other languages pass through as they are.
 */
export function fullGerman(text: string): string {
  return text
    .replace(/\b(geht|gibt|war|klappt|passt)['’]s\b/gi, "$1 es")
    .replace(/\b(w|W)ie gehts\b/g, "$1ie geht es")
    .replace(/\b(w|W)ie geht (dir|Ihnen|euch)\b/g, "$1ie geht es $2");
}
