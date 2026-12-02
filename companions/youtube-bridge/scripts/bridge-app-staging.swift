import Foundation

// Ask macOS to pick a temporary location on the installed app's volume. — GPT-6.2 Sol
let location = URL(fileURLWithPath: CommandLine.arguments[1])
let directory = try FileManager.default.url(
    for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: location, create: true
)
print(directory.path)
