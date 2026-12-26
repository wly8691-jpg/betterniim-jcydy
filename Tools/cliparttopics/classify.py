#!/usr/bin/env python3
"""Give every icon a topic a teacher would actually look under.

The upstream sets each ship their own categories, and between them they are
unusable: 28% of the catalogue lands in "General", "Maths" and "Math" are
different categories, and there are topics called "Component" and "Cursors".
None of that is wrong, it is just organised for the developers who drew the
icons rather than for someone making a name badge.

This assigns one topic per icon from its tags, name and upstream category, and
writes it back into the index as `topic`. Rerunnable: the rules live here, so a
mis-filed icon is fixed by editing a list rather than by hand-editing 19,000
entries.
"""
import json, re, sys, collections
from pathlib import Path

INDEX = Path(__file__).resolve().parents[2] / "Sources/StencilKit/Resources/clipart-index.json"

# Ordered: the first topic whose keywords match wins, so put the specific
# topics above the general ones.
TOPICS = [
    ("animals", ["animal", "cat", "dog", "bird", "fish", "horse", "cow", "pig", "sheep",
                 "bear", "lion", "tiger", "elephant", "monkey", "rabbit", "mouse", "rat",
                 "frog", "snake", "turtle", "butterfly", "bee", "spider", "insect", "bug",
                 "duck", "chicken", "hen", "rooster", "penguin", "owl", "fox", "wolf",
                 "deer", "whale", "dolphin", "shark", "octopus", "crab", "snail", "paw",
                 "feather", "egg", "nest", "dragon", "unicorn", "dinosaur", "panda",
                 "koala", "kangaroo", "giraffe", "zebra", "hippo", "rhino", "camel",
                 "goat", "donkey", "squirrel", "hedgehog", "bat"]),
    ("food", ["food", "drink", "fruit", "vegetable", "apple", "banana", "orange", "grape",
              "strawberry", "cherry", "lemon", "melon", "pineapple", "peach", "pear",
              "carrot", "potato", "tomato", "onion", "corn", "pepper", "mushroom",
              "bread", "cake", "cookie", "biscuit", "pizza", "burger", "sandwich",
              "cheese", "milk", "coffee", "tea", "juice", "water bottle", "wine", "beer",
              "cup", "mug", "plate", "bowl", "fork", "knife", "spoon", "cutlery",
              "restaurant", "kitchen", "cook", "chef", "candy", "sweet", "chocolate",
              "ice cream", "honey", "salt", "rice", "noodle", "soup", "salad", "meat",
              "shrimp", "lobster", "prawn",
              "shrimp", "lobster", "prawn",
              "fish food", "breakfast", "lunch", "dinner", "picnic", "bottle"]),
    ("school", ["school", "class", "classroom", "teacher", "student", "pupil", "book",
                "library", "read", "write", "pencil", "pen", "eraser", "ruler", "crayon",
                "notebook", "backpack", "homework", "lesson", "study", "learn",
                "education", "graduation", "diploma", "certificate", "abacus", "blackboard",
                "whiteboard", "chalk", "desk", "alphabet", "spelling",
                "dictionary", "bookmark", "glue", "scissors", "paperclip", "stapler",
                "highlighter", "marker", "notepad", "exam", "test", "quiz", "grade"]),
    ("nature", ["nature", "plant", "tree", "flower", "leaf", "grass", "garden", "forest",
                "mountain", "hill", "river", "lake", "sea", "ocean", "beach", "desert",
                "island", "volcano", "rock", "stone", "soil", "seed", "sprout", "root",
                "branch", "wood", "cactus", "palm", "rose", "tulip", "sunflower",
                "mushroom nature", "weather", "sun", "moon", "star sky", "cloud", "rain",
                "snow", "storm", "thunder", "lightning", "wind", "rainbow", "fog",
                "temperature", "season", "spring", "summer", "autumn", "winter",
                "eco", "environment", "recycle", "sustainability", "earth", "planet"]),
    ("people", ["people", "person", "user", "man", "woman", "boy", "girl", "child",
                "baby", "family", "friend", "team", "group", "crowd", "face", "head",
                "hand", "finger", "foot", "leg", "arm", "eye", "ear", "nose", "mouth",
                "hair", "body", "smile", "emotion", "happy", "sad", "angry", "cry",
                "laugh", "gesture", "wave", "clap", "point", "thumb", "avatar",
                "profile", "account", "identity", "worker", "job", "nurse", "doctor",
                "police", "firefighter", "farmer", "king", "queen", "clothes", "shirt",
                "hat", "shoe", "dress", "glasses", "mask"]),
    ("sport", ["sport", "game", "play", "ball", "football", "soccer", "basketball",
               "tennis", "baseball", "golf", "rugby", "volleyball", "swim", "run",
               "cycle", "bike race", "ski", "skate", "surf", "climb", "gym", "fitness",
               "exercise", "yoga", "dance", "medal", "trophy", "podium", "team sport",
               "goal", "referee", "whistle", "racket", "bat sport", "helmet", "dice",
               "chess", "puzzle", "card game", "controller", "gaming", "toy", "kite",
               "balloon", "playground", "swing", "slide"]),
    ("science", ["science", "maths", "math", "number", "count", "add", "subtract",
                 "multiply", "divide", "equal", "percent", "fraction", "decimal",
                 "geometry", "angle", "triangle math", "circle math", "square math",
                 "graph", "chart", "statistic", "data", "measure", "scale", "balance",
                 "experiment", "lab", "laboratory", "flask", "test tube", "microscope",
                 "telescope", "atom", "molecule", "dna", "magnet", "gravity", "physics",
                 "chemistry", "biology", "space", "rocket", "satellite", "astronaut",
                 "galaxy", "orbit", "calculator", "formula", "equation", "sigma", "pi"]),
    ("art", ["art", "music", "paint", "brush", "palette", "colour", "color", "draw",
             "sketch", "canvas", "gallery", "museum", "sculpture", "craft", "sew",
             "knit", "photo", "camera", "film", "movie", "cinema", "theatre", "mask art",
             "note music", "guitar", "piano", "drum", "violin", "trumpet", "flute",
             "microphone", "headphone", "speaker", "radio", "song", "melody", "band",
             "concert", "instrument", "record", "vinyl", "playlist", "volume"]),
    ("travel", ["travel", "transport", "car", "bus", "train", "tram", "plane", "flight",
                "airport", "boat", "ship", "sail", "bicycle", "bike", "motorcycle",
                "scooter", "truck", "van", "taxi", "metro", "subway", "road", "street",
                "traffic", "map", "compass", "navigation", "gps", "location", "pin map",
                "route", "journey", "trip", "luggage", "suitcase", "passport", "ticket",
                "hotel", "camp", "tent", "backpack travel", "world", "globe", "flag",
                "country", "wheel", "fuel", "parking"]),
    ("buildings", ["building", "house", "home", "roof", "door", "window", "wall",
                   "stair", "room", "kitchen room", "bathroom", "bedroom", "garage",
                   "office", "shop", "store", "market", "bank", "church", "temple",
                   "mosque", "castle", "tower", "bridge", "factory", "farm", "barn",
                   "hospital building", "city", "town", "village", "apartment",
                   "skyscraper", "construction", "brick", "fence", "gate"]),
    ("health", ["health", "medical", "medicine", "pill", "tablet med", "syringe",
                "bandage", "plaster", "first aid", "hospital", "ambulance", "stethoscope",
                "heart rate", "pulse", "wheelchair", "accessibility", "disability",
                "hygiene", "soap", "wash", "toothbrush", "sleep", "rest", "safety",
                "warning", "danger", "hazard", "alert", "emergency", "fire", "extinguisher",
                "exit", "helmet safety", "shield safety", "lock", "secure", "virus",
                "bacteria", "vaccine", "allergy", "temperature body"]),
    ("technology", ["technology", "computer", "laptop", "desktop", "monitor", "screen",
                    "keyboard", "mouse device", "phone", "mobile", "tablet", "device",
                    "server", "database", "cloud computing", "network", "wifi",
                    "bluetooth", "internet", "web", "browser", "code", "program",
                    "software", "app", "bug software", "terminal", "console", "chip",
                    "processor", "memory", "battery", "charge", "plug", "cable", "usb",
                    "printer", "scanner", "robot", "ai", "circuit", "signal", "antenna"]),
    ("time", ["time", "clock", "watch", "alarm", "timer", "stopwatch", "hourglass",
              "calendar", "date", "day", "week", "month", "year", "schedule", "agenda",
              "deadline", "history", "past", "future", "morning", "evening", "night"]),
    ("symbols", ["arrow", "chevron", "caret", "direction", "up", "down", "left", "right",
                 "symbol", "sign", "icon", "check", "tick", "cross", "close", "plus",
                 "minus", "star", "heart", "like", "bookmark symbol", "tag", "label",
                 "badge", "award", "crown", "gem", "diamond", "key", "gift", "bell alert",
                 "notification", "flag symbol", "pin", "link", "share", "search",
                 "filter", "sort", "menu", "settings", "gear", "tool", "wrench",
                 "hammer", "screwdriver", "trash", "delete", "archive", "folder",
                 "file", "document", "copy", "paste", "cut", "save", "download",
                 "upload", "refresh", "sync", "undo", "redo", "power", "toggle"]),
    ("shapes", ["shape", "rectangle", "square", "circle", "oval", "triangle", "polygon",
                "hexagon", "pentagon", "octagon", "line", "curve", "dot", "grid",
                "layout", "frame", "border", "corner", "layer", "align", "distribute"]),
    ("text", ["text", "font", "typography", "bold", "italic", "underline", "heading",
              "paragraph", "quote", "list", "bullet", "indent", "case", "size text"]),
]

FROM_CATEGORY = {
    "Animals": "animals", "Food": "food", "School": "school", "Nature": "nature",
    "Weather": "nature", "Sustainability": "nature", "People": "people",
    "Account": "people", "Social": "people", "Sport": "sport", "Gaming": "sport",
    "Science": "science", "Maths": "science", "Math": "science", "Charts": "science",
    "Art": "art", "Music": "art", "Multimedia": "art", "Travel": "travel",
    "Transportation": "travel", "Navigation": "travel", "Buildings": "buildings",
    "Home": "buildings", "Shopping": "buildings", "Finance": "buildings",
    "Health": "health", "Safety": "health", "Security": "health",
    "Technology": "technology", "Connectivity": "technology", "Files": "technology",
    "Communication": "technology", "Mail": "technology", "Time": "time",
    "Symbols": "symbols", "Notifications": "symbols", "Tools": "symbols",
    "Cursors": "symbols", "Shapes": "shapes", "Layout": "shapes",
    "Component": "shapes", "Text": "text", "Emoji": "people",
}

WORD = re.compile(r"[a-z0-9]+")


def topic_for(entry):
    haystack = " ".join(
        [entry.get("name", ""), entry.get("id", "").split("/")[-1].replace("-", " ")]
        + (entry.get("tags") or [])
    ).lower()
    words = set(WORD.findall(haystack))

    for topic, keywords in TOPICS:
        for keyword in keywords:
            parts = keyword.split()
            if len(parts) == 1:
                if parts[0] in words:
                    return topic
            elif all(p in words for p in parts):
                return topic

    mapped = FROM_CATEGORY.get(entry.get("category"))
    return mapped or "other"


def main():
    data = json.loads(INDEX.read_text())
    counts = collections.Counter()
    for entry in data["entries"]:
        entry["topic"] = topic_for(entry)
        counts[entry["topic"]] += 1

    INDEX.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")) + "\n")
    total = sum(counts.values())
    for topic, n in counts.most_common():
        print(f"  {topic:<12} {n:>6}  {n / total:5.1%}")
    print(f"\n{total} icons in {len(counts)} topics")


if __name__ == "__main__":
    main()
