/**
 * What the API answers when somebody tries, with the shared demo account, something that would
 * spoil it for the rest or reach real people. The web shows these texts as they arrive.
 */
export const demoAccountMessages = {
    ownAccount: 'Esta cuenta demo es compartida: para hacer esto, usa tu propia cuenta.',
    publish: 'La cuenta demo no puede publicar eventos. Guárdalo como borrador.',
    withdraw: 'En la cuenta demo no se puede cancelar ni despublicar un evento.',
} as const;

/** `message` if it explains a refusal of the shared demo account; `undefined` if it does not. */
export const demoAccountRefusal = (message: string | undefined): string | undefined =>
    Object.values(demoAccountMessages).find((known) => known === message);
