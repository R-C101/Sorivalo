import Foundation

func testProjectLinks() {
    let empty = ProjectLinks(info: [:])
    expect(empty.repository == nil && empty.sponsorship == nil, "no support prompts before publication")
    let valid = ProjectLinks(info: [
        "RimlightRepositoryURL": "https://github.com/example/sample",
        "RimlightSupportURL": "https://github.com/sponsors/example",
    ])
    expect(
        valid.repository != nil && valid.sponsorship != nil, "GitHub project and sponsor pages are independent")
    let coffee = ProjectLinks(info: ["RimlightSupportURL": "https://buymeacoffee.com/example"])
    expect(coffee.repository == nil && coffee.sponsorship != nil, "optional coffee link without repository")
    let unrelated = ProjectLinks(info: [
        "RimlightRepositoryURL": "https://github.com.example.com/owner/repo",
        "RimlightSupportURL": "https://buymeacoffee.com@example.org/creator",
    ])
    expect(unrelated.repository == nil && unrelated.sponsorship == nil, "reject unrelated support hosts")
}
