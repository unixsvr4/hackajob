import re

MORSE_CODE = {
    "A": ".-", "B": "-...", "C": "-.-.", "D": "-..", "E": ".", "F": "..-.",
    "G": "--.", "H": "....", "I": "..", "J": ".---", "K": "-.-", "L": ".-..",
    "M": "--", "N": "-.", "O": "---", "P": ".--.", "Q": "--.-", "R": ".-.",
    "S": "...", "T": "-", "U": "..-", "V": "...-", "W": ".--", "X": "-..-",
    "Y": "-.--", "Z": "--..",
    "0": "-----", "1": ".----", "2": "..---", "3": "...--", "4": "....-",
    "5": ".....", "6": "-....", "7": "--...", "8": "---..", "9": "----.",
    ".": ".-.-.-", ",": "--..--", "?": "..--..", "'": ".----.", "!": "-.-.--",
    "/": "-..-.", "(": "-.--.", ")": "-.--.-", "&": ".-...", ":": "---...",
    ";": "-.-.-.", "=": "-...-", "+": ".-.-.", "-": "-....-", "_": "..--.-",
    '"': '.-..-.', "$": "...-..-", "@": ".--.-.",
}
MORSE_TO_CHAR = {code: char for char, code in MORSE_CODE.items()}

INVALID = "Invalid Morse Code Or Spacing"


class Solution:

    def run(self, morseToEnglish, textToTranslate):
        #
        # Write your code below; return type and arguments should be according to the problem's requirements
        #

        if morseToEnglish:
            translatedText = self._morse_to_english(textToTranslate)
        else:
            translatedText = self._english_to_morse(textToTranslate)
        return translatedText

    def _english_to_morse(self, text):
        # A run of N consecutive English spaces becomes N*3 morse spaces
        # (a single word boundary is one English space -> three morse
        # spaces); letters within a word are joined by a single space.
        chunks = re.split(r"( +)", text)
        out = []
        for chunk in chunks:
            if chunk == "":
                continue
            if chunk[0] == " ":
                out.append(" " * (len(chunk) * 3))
            else:
                letters = [MORSE_CODE[ch.upper()] for ch in chunk if ch.upper() in MORSE_CODE]
                out.append(" ".join(letters))
        return "".join(out)

    def _morse_to_english(self, morse):
        if morse == "":
            return INVALID

        chunks = re.split(r"( +)", morse)
        out = []
        word_letters = []
        for chunk in chunks:
            if chunk == "":
                continue
            if chunk[0] == " ":
                n = len(chunk)
                if n == 1:
                    # single space: separates two letters within the same word
                    continue
                if n % 3 != 0:
                    return INVALID
                out.append("".join(word_letters))
                word_letters = []
                out.append(" " * (n // 3))
            else:
                if chunk not in MORSE_TO_CHAR:
                    return INVALID
                word_letters.append(MORSE_TO_CHAR[chunk])
        out.append("".join(word_letters))
        return "".join(out).lower()


if __name__ == "__main__":
    s = Solution()
    english = "The wizard quickly jinxed the gnomes before they vaporized."
    morse = s.run(False, english)
    print(morse)
    print(s.run(True, morse))
