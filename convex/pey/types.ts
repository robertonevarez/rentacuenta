export type CodiStatus = "PENDING" | "PROCESSING" | "ACTIVE" | "ERROR";

export type PeyError = {
  ok: false;
  httpStatus: number;
  type: string;
  message: string;
  requestId?: string;
};

export type PeyResult<T> = ({ ok: true } & T) | PeyError;

export type RegisterBankAccountInput = {
  alias: string;
  name: string;
  clabe: string;
  entity: "PERSON" | "BUSINESS";
};

export type BankAccountInfo = {
  id: string;
  codiStatus: CodiStatus;
  errorMessage?: string;
};

export type PeyMetadata = Record<string, string | number | boolean | null>;

export type CreatePushInput = {
  amount: number;
  phoneNumber: string;
  concept: string;
  expiration: number;
  numRef: string;
  bankAccountId: string;
  metadata: PeyMetadata;
};

export type CreateQrInput = {
  amount: number;
  concept: string;
  expiration: number;
  numRef: string;
  bankAccountId: string;
  metadata: PeyMetadata;
};

export interface PeyClient {
  readonly mode: "fake" | "live";
  registerBankAccount(input: RegisterBankAccountInput): Promise<PeyResult<{ id: string; codiStatus: CodiStatus }>>;
  getBankAccount(id: string): Promise<PeyResult<BankAccountInfo>>;
  createPush(input: CreatePushInput): Promise<PeyResult<{ transactionId: string; codiId: string }>>;
  createQr(input: CreateQrInput): Promise<PeyResult<{ id: string; qrString: string }>>;
}
