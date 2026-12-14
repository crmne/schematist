# frozen_string_literal: true

require "spec_helper"

RSpec.describe Schematist::Schema, "subclassing a schema class" do
  include SchemaBuilders

  let(:resource_schema) do
    build_schema_class do
      description "A resource"
      string :id
      string :status, enum: %w[active archived]
      string :created_at, required: false
    end
  end

  it "keeps the parent's properties and adds its own" do
    user_schema = Class.new(resource_schema) { string :email }

    expect(user_schema.properties.keys).to eq(%i[id status created_at email])
    expect(user_schema.new.to_json_schema["required"]).to eq(%w[id status email])
  end

  it "lets a subclass redefine an inherited property" do
    user_schema = Class.new(resource_schema) do
      string :status, enum: %w[active]
      string :id, required: false
    end

    output = user_schema.new.to_json_schema
    expect(output["properties"]["status"]["enum"]).to eq(%w[active])
    expect(output["required"]).to eq(%w[status])
  end

  it "leaves the parent untouched" do
    Class.new(resource_schema) { string :email, required: false }

    expect(resource_schema.properties.keys).to eq(%i[id status created_at])
    expect(resource_schema.required_properties).to eq(%i[id status])
  end

  it "inherits through several levels" do
    user_schema = Class.new(resource_schema) { string :email }
    admin_schema = Class.new(user_schema) { boolean :superuser }

    expect(admin_schema.properties.keys).to eq(%i[id status created_at email superuser])
  end

  it "keeps nested state apart from the parent" do
    parent = build_schema_class do
      keys_matching(/^x-/) { string }
      define(:money) { number :amount }
      given(kind: "refund") { string :reason }
      dependent(:card) { requires :expiry }
    end

    Class.new(parent) do
      keys_matching(/^y-/) { string }
      define(:address) { string :street }
      given(kind: "sale") { string :receipt }
      dependent(:iban) { requires :bic }
    end

    output = parent.new.to_json_schema
    expect(output["patternProperties"].keys).to eq(["^x-"])
    expect(output["$defs"].keys).to eq(["money"])
    expect(parent.conditions.size).to eq(1)
    expect(parent.dependencies.keys).to eq(["card"])
  end

  it "lets a subclass change an inherited dependency without changing the parent or a sibling" do
    parent = build_schema_class do
      string :card, required: false
      dependent(:card) do
        requires :expiry
        string :holder
      end
    end
    child = Class.new(parent)
    sibling = Class.new(parent)

    child.dependencies["card"].requires(:cvv)
    child.dependencies["card"].string(:issuer)

    expect(child.dependencies["card"].to_schema[:required]).to contain_exactly("holder", "expiry", "cvv", "issuer")
    [parent, sibling].each do |schema|
      expect(schema.dependencies["card"].to_schema[:required]).to contain_exactly("holder", "expiry")
    end
  end

  it "keeps an inherited dependency's own title" do
    parent = build_schema_class do
      string :card, required: false
      dependent(:card) do
        title "Card details"
        string :holder
      end
    end

    expect(Class.new(parent).dependencies["card"].to_schema[:title]).to eq("Card details")
  end

  it "keeps inherited strings apart from the parent" do
    parent = build_schema_class { string :status, enum: [+"active"] }
    child = Class.new(parent)

    child.properties[:status][:enum].first.replace("archived")

    expect(parent.properties[:status][:enum]).to eq(["active"])
  end

  it "does not pass a parent's later properties to an existing subclass" do
    user_schema = Class.new(resource_schema)
    resource_schema.string :updated_at

    expect(user_schema.properties.keys).to eq(%i[id status created_at])
  end

  it "inherits from a schema built with Schema.create" do
    created = Schematist::Schema.create { string :id }
    user_schema = Class.new(created) { string :email }

    expect(user_schema.properties.keys).to eq(%i[id email])
  end

  it "inherits the description and still takes the subclass's own title" do
    stub_const("UserSchema", Class.new(resource_schema))

    output = UserSchema.new.to_json_schema
    expect(output["title"]).to eq("UserSchema")
    expect(output["description"]).to eq("A resource")
  end

  it "keeps a parent's explicit title to the parent" do
    resource_schema.title "Resource"
    stub_const("UserSchema", Class.new(resource_schema))

    expect(resource_schema.new.to_json_schema["title"]).to eq("Resource")
    expect(UserSchema.new.to_json_schema["title"]).to eq("UserSchema")
  end
end
