-- =====================================================================
-- AP Three-Way Match Pipeline — source schemas
-- Each schema stands in for one real system:
--   ref     -> reference data (vendors, products)
--   shopify -> customer orders (online + POS)
--   slacky  -> purchase orders sent to vendors
--   ramp    -> vendor invoices received by email
--   qa      -> answer key of errors planted by the data generator
-- =====================================================================

CREATE SCHEMA IF NOT EXISTS ref;
CREATE SCHEMA IF NOT EXISTS shopify;
CREATE SCHEMA IF NOT EXISTS slacky;
CREATE SCHEMA IF NOT EXISTS ramp;
CREATE SCHEMA IF NOT EXISTS qa;

-- ---------------------------------------------------------------------
-- Reference data
-- ---------------------------------------------------------------------
CREATE TABLE ref.vendors (
    vendor_id           INT PRIMARY KEY,
    vendor_name         TEXT NOT NULL,
    invoice_email       TEXT,
    payment_terms_days  INT  NOT NULL DEFAULT 30,      -- Net 30, Net 60 ...
    drop_ship_fee       NUMERIC(10,2) NOT NULL DEFAULT 0,
    created_at          TIMESTAMP NOT NULL DEFAULT now()
);

CREATE TABLE ref.products (
    sku          TEXT PRIMARY KEY,
    description  TEXT NOT NULL,
    category     TEXT,
    vendor_id    INT  NOT NULL REFERENCES ref.vendors(vendor_id),
    unit_cost    NUMERIC(10,2) NOT NULL,   -- agreed cost from vendor
    list_price   NUMERIC(10,2) NOT NULL    -- our selling price
);

-- ---------------------------------------------------------------------
-- Shopify: customer orders
-- ---------------------------------------------------------------------
CREATE TABLE shopify.orders (
    order_id      BIGINT PRIMARY KEY,
    order_number  TEXT NOT NULL UNIQUE,
    channel       TEXT NOT NULL CHECK (channel IN ('online', 'pos')),
    customer_id   BIGINT,
    order_date    TIMESTAMP NOT NULL,
    status        TEXT NOT NULL CHECK (status IN ('open', 'fulfilled', 'canceled', 'refunded')),
    total         NUMERIC(12,2) NOT NULL
);

CREATE TABLE shopify.order_lines (
    order_id          BIGINT NOT NULL REFERENCES shopify.orders(order_id),
    line_no           INT    NOT NULL,
    sku               TEXT   NOT NULL REFERENCES ref.products(sku),
    qty               INT    NOT NULL CHECK (qty > 0),
    sell_price        NUMERIC(10,2) NOT NULL,
    fulfillment_type  TEXT   NOT NULL CHECK (fulfillment_type IN ('drop_ship', 'store_stock')),
    PRIMARY KEY (order_id, line_no)
);

-- ---------------------------------------------------------------------
-- Slacky: purchase orders sent to vendors
-- (only drop-ship lines should end up on a PO)
-- ---------------------------------------------------------------------
CREATE TABLE slacky.purchase_orders (
    po_number   TEXT PRIMARY KEY,
    order_id    BIGINT REFERENCES shopify.orders(order_id),
    vendor_id   INT    NOT NULL REFERENCES ref.vendors(vendor_id),
    po_date     TIMESTAMP NOT NULL,
    status      TEXT NOT NULL CHECK (status IN ('sent', 'confirmed', 'closed', 'canceled'))
);

CREATE TABLE slacky.po_lines (
    po_number   TEXT NOT NULL REFERENCES slacky.purchase_orders(po_number),
    line_no     INT  NOT NULL,
    sku         TEXT NOT NULL REFERENCES ref.products(sku),
    qty         INT  NOT NULL CHECK (qty > 0),
    unit_cost   NUMERIC(10,2) NOT NULL,
    PRIMARY KEY (po_number, line_no)
);

-- ---------------------------------------------------------------------
-- Ramp: vendor invoices (arrive by email)
-- NOTE: invoice_number is deliberately NOT unique — the same invoice
-- can be emailed twice, and catching that is one of our checks.
-- ---------------------------------------------------------------------
CREATE TABLE ramp.vendor_invoices (
    ramp_invoice_id  BIGSERIAL PRIMARY KEY,
    invoice_number   TEXT NOT NULL,
    vendor_id        INT  NOT NULL REFERENCES ref.vendors(vendor_id),
    po_number        TEXT,                 -- sometimes missing on real invoices
    invoice_date     DATE NOT NULL,
    due_date         DATE NOT NULL,
    subtotal         NUMERIC(12,2) NOT NULL,
    freight          NUMERIC(10,2) NOT NULL DEFAULT 0,
    fees             NUMERIC(10,2) NOT NULL DEFAULT 0,
    tax              NUMERIC(10,2) NOT NULL DEFAULT 0,
    total            NUMERIC(12,2) NOT NULL,
    received_at      TIMESTAMP NOT NULL,
    source_file      TEXT                  -- PDF filename it was extracted from
);

CREATE TABLE ramp.invoice_lines (
    ramp_invoice_id  BIGINT NOT NULL REFERENCES ramp.vendor_invoices(ramp_invoice_id),
    line_no          INT    NOT NULL,
    sku              TEXT   NOT NULL,      -- no FK: vendor may bill a SKU we don't know
    qty              INT    NOT NULL,
    unit_price       NUMERIC(10,2) NOT NULL,
    PRIMARY KEY (ramp_invoice_id, line_no)
);

-- ---------------------------------------------------------------------
-- QA: answer key written by the generator, used to score the pipeline
-- ---------------------------------------------------------------------
CREATE TABLE qa.planted_errors (
    error_id     BIGSERIAL PRIMARY KEY,
    error_type   TEXT NOT NULL,   -- price_variance, qty_variance, duplicate_invoice,
                                  -- missing_po, unexpected_fees, canceled_order_billed,
                                  -- store_stock_billed, sku_substitution, negative_margin
    record_type  TEXT NOT NULL,   -- 'invoice' or 'invoice_line'
    record_ref   TEXT NOT NULL,   -- e.g. invoice_number or invoice_number:line_no
    note         TEXT
);
