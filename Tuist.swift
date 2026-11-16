import ProjectDescription

let tuist = Tuist(
    project: .tuist(
        compatibleXcodeVersions: .upToNextMajor("26.0"),
        swiftVersion: "6.2",
        generationOptions: .options(defaultSwiftVersion: "6.0")
    )
)
