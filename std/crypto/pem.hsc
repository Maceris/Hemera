package crypto

import base64 from "std:encoding/base64"

/*
 * PEM (RFC 7468): the text form keys and certificates are kept in, base64 between BEGIN and END lines.
 *
 *     -----BEGIN CERTIFICATE-----
 *     MIIBszCCAVmgAwIBAgIU...
 *     -----END CERTIFICATE-----
 *
 * pem_certificates turns a file of them, like a set of trust anchors, into the DER certificates one after
 * another that x509_verify_chain takes:
 *
 *     count := crypto.pem_certificates(file_text, der_buffer) or_else ...
 *     verdict := crypto.x509_verify_chain(chain, der_buffer[0..<count], now, .SERVER)
 *
 * The base64 is decoded with std:encoding/base64's decode, strictly: only the standard alphabet, padding to whole
 * groups of four, and no bits left over that aren't 0, so a value has one encoding. Whitespace between characters is
 * skipped, as PEM wraps lines.
 */

/** A PEM block found in text: its label, and its base64 body, views of the text. */
PemBlock :: struct {
    /** The label between BEGIN and the dashes, like CERTIFICATE or PRIVATE KEY. */
    label : u8[],
    /** The base64 text between the BEGIN and END lines, line breaks and all, for base64.decode. */
    body : u8[],
    /** The text after the END line's dashes, where the next block may be. */
    rest : u8[],
}

/**
 * Say whether text has some bytes at a position.
 *
 * @param text The text.
 * @param at The position.
 * @param wanted The bytes.
 * @return Whether text from at starts with wanted.
 */
pem_has :: fn(text : u8[], at : usize, wanted : string) -> bool {
    if at > text.count || wanted.count > text.count - at {
        return false
    }
    for c, i in wanted {
        if at + i >= text.count || text[at + i] != cast[u8](c) {
            return false
        }
    }
    return true
}

/**
 * Find the next PEM block in text (RFC 7468): a -----BEGIN label----- line, base64, then -----END label----- with
 * the same label. Text before the BEGIN line is skipped, as RFC 7468 allows explanations there.
 *
 * @param text The text, of any length.
 * @return The block, its views of text; or null when there's no BEGIN line, or no END line with its label after it.
 */
pem_next :: fn(text : u8[]) -> PemBlock? {
    for begin in 0..<text.count {
        if pem_has(text, begin, "-----BEGIN ") {
            label_start := begin + 11
            label_end := label_start
            loop {
                label_end += 1
            }
            while label_end < text.count && text[label_end] != cast[u8]('-')
            if label_start > label_end || label_end > text.count || !pem_has(text, label_end, "-----") {
                return null
            }
            label := text[label_start..<label_end]
            body_start := label_end + 5
            for end in body_start..<text.count {
                if pem_has(text, end, "-----END ") {
                    after := end + 9
                    label_after := after + label.count
                    if after > text.count || label_after > text.count || label_after < after {
                        return null
                    }
                    if !der_same(text[after..<label_after], label) || !pem_has(text, label_after, "-----") {
                        return null
                    }
                    finish := after + label.count + 5
                    if body_start > end || finish > text.count {
                        return null
                    }
                    return PemBlock.{label = label, body = text[body_start..<end], rest = text[finish..<text.count]}
                }
            }
            return null
        }
    }
    return null
}

/**
 * Decode every CERTIFICATE block in PEM text into DER certificates one after another, as x509_verify_chain takes a
 * chain or a set of anchors.
 *
 * @param text The text, of any length: blocks of other labels, and text between blocks, are skipped.
 * @param output Where the DER goes, each certificate after the one before.
 * @return How many bytes were written, 0 when there's no certificate; or null when a CERTIFICATE block isn't base64,
 *     or output is too small.
 */
pem_certificates :: fn(text : u8[], output : mut u8[]) -> usize? {
    written : usize = 0
    rest := text
    loop {
        block := pem_next(rest) or_return written
        rest = block.rest
        if der_same(block.label, bit_cast[u8[]]("CERTIFICATE")) {
            if written > output.count {
                return null
            }
            count := base64.decode(block.body, output[written % (output.count + 1)..<output.count]) or_return null
            written += count
        }
    }
    while rest.count != 0
    return written
}
